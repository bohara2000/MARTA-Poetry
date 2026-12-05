"""
MARTA Poetry — Azure Functions
================================
Two timer-triggered functions that keep the radio station alive:

  1. generate_daily_poems  — 7 AM / 3 PM / 11 PM UTC
     Calls POST /api/poetry on the App Service backend for every route that
     has a defined personality, so the graph always has fresh material.
     Runs one hour before each stream regeneration.

  2. regenerate_stream     — every 8 hours (00:00 / 08:00 / 16:00 UTC)
     Pulls poems from Cosmos DB, assembles a new audio stream, and uploads
     it to Azure Blob Storage so the radio endpoint always has fresh audio.
     This replaces the old in-process APScheduler job in backend/app.py.

The stream function needs native libraries (libfluidsynth, ffmpeg, the
TimGM6mb soundfont), so it is deployed as a custom container: see
functions/Dockerfile, which also copies the backend modules it imports.

App settings needed in the Function App:
    OPENAI_API_KEY
    STORAGE_CONNECTION_STRING  (or STORAGE_ACCOUNT_NAME + STORAGE_ACCOUNT_KEY)
    COSMOS_ENDPOINT, COSMOS_KEY, COSMOS_DATABASE   (poem source for the stream)
    STREAMS_CONTAINER_NAME     (default: "streams")
    STREAM_DURATION_MIN        (default: "10")
    STREAM_REGEN_SCHEDULE      (default: "0 0 */8 * * *")
    STREAM_RUN_ON_STARTUP      (default: "false"; local testing only)
    BACKEND_BASE_URL           (default: https://marta-poetry-app.azurewebsites.net)
    POEM_STORY_INFLUENCE       (default: "0.7")
"""

import azure.functions as func
import logging
import os
import sys
import time
import urllib.request
import urllib.error
import json
import tempfile
from pathlib import Path

app = func.FunctionApp()

# The Azure SDKs (Cosmos, Blob) log every HTTP request/response at INFO, which
# the Functions worker forwards to Application Insights. Keep only warnings.
logging.getLogger("azure").setLevel(logging.WARNING)

# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

def _backend_dir() -> Path:
    """
    Locate the backend package: functions/backend/ inside the container image
    (see Dockerfile), or ../backend/ when running from the repo with `func start`.
    """
    here = Path(__file__).resolve().parent
    for candidate in (here / "backend", here.parent / "backend"):
        if (candidate / "stream_generator.py").exists():
            return candidate
    raise RuntimeError(f"backend/ not found next to or above {here}")


def _setup_backend_path() -> Path:
    """Add the backend directory to sys.path so we can import our generator."""
    backend = _backend_dir()
    if str(backend) not in sys.path:
        sys.path.insert(0, str(backend))
    return backend


def _post_json(url: str, payload: dict, timeout: int = 120) -> dict:
    """Simple HTTP POST returning parsed JSON. Raises on HTTP errors."""
    data = json.dumps(payload).encode("utf-8")
    req = urllib.request.Request(
        url,
        data=data,
        headers={"Content-Type": "application/json"},
        method="POST",
    )
    with urllib.request.urlopen(req, timeout=timeout) as resp:
        return json.loads(resp.read().decode("utf-8"))


def _generate_poem_with_backoff(url: str, payload: dict, route_id: str) -> bool:
    """
    POST to /api/poetry with exponential backoff on 429 (rate-limit) responses.
    Returns True on success, False after all retries are exhausted.
    """
    max_attempts = 5
    base_delay   = 10  # seconds

    for attempt in range(1, max_attempts + 1):
        try:
            result = _post_json(url, payload)
            poem_id = result.get("poem_id", "?")
            title   = result.get("title", "untitled")
            logging.info(f"  ✅  {route_id} → '{title}' ({poem_id})")
            return True

        except urllib.error.HTTPError as exc:
            if exc.code == 429:
                delay = base_delay * (2 ** (attempt - 1))
                logging.warning(
                    f"  ⏳  {route_id} rate-limited (attempt {attempt}/{max_attempts}). "
                    f"Retrying in {delay}s…"
                )
                time.sleep(delay)
            else:
                logging.error(f"  ❌  {route_id} HTTP {exc.code}: {exc.reason}")
                return False

        except Exception as exc:
            logging.error(f"  ❌  {route_id} unexpected error: {exc}", exc_info=True)
            return False

    logging.error(f"  ❌  {route_id} exhausted all retries — skipping.")
    return False


# ---------------------------------------------------------------------------
# Function 1 — Poem generation (3x daily, one hour before each stream)
# ---------------------------------------------------------------------------

@app.timer_trigger(
    schedule="0 0 7,15,23 * * *",   # 7 AM / 3 PM / 11 PM UTC — 1 hour before each stream
    arg_name="timer",
    run_on_startup=False,
    use_monitor=True,
)
def generate_daily_poems(timer: func.TimerRequest) -> None:
    """
    Generate one new poem for every route that has a defined personality.
    Runs three times a day, one hour before each stream regeneration
    (streams fire at midnight / 8 AM / 4 PM UTC), so new poems are always
    available when the stream is assembled.

    Calls the App Service /api/poetry endpoint so the full talent-economy
    pipeline (personality loading, prompt building, graph persistence) runs
    exactly as it does when a user clicks Generate in the UI.
    """
    if timer.past_due:
        logging.warning("Timer is past due — running anyway.")

    backend_url     = os.getenv("BACKEND_BASE_URL", "https://marta-poetry-app.azurewebsites.net").rstrip("/")
    story_influence = float(os.getenv("POEM_STORY_INFLUENCE", "0.7"))
    poetry_endpoint = f"{backend_url}/api/poetry"

    # Fetch the list of routes that have personalities directly from the backend
    personalities_endpoint = f"{backend_url}/api/routes/personalities"
    try:
        with urllib.request.urlopen(personalities_endpoint, timeout=30) as resp:
            routes = json.loads(resp.read().decode("utf-8"))
        if not isinstance(routes, list):
            # Some backends return {"routes": [...]}
            routes = routes.get("routes", list(routes.keys()) if isinstance(routes, dict) else [])
    except Exception as exc:
        logging.warning(
            f"Could not fetch personality route list from API ({exc}). "
            "Falling back to local route_personalities.json."
        )
        personalities_file = _backend_dir() / "data" / "route_personalities.json"
        try:
            with open(personalities_file) as f:
                routes = list(json.load(f).keys())
        except Exception as file_exc:
            logging.error(f"Could not read local personalities file: {file_exc}")
            raise

    logging.info(f"🎭  Generating poems for {len(routes)} personality-defined routes…")

    succeeded = 0
    failed    = 0

    for route_id in routes:
        # Strip the "MARTA_" prefix — the /api/poetry endpoint accepts bare route numbers
        route_param = route_id.replace("MARTA_", "") if route_id.startswith("MARTA_") else route_id

        payload = {
            "route":            route_param,
            "story_influence":  story_influence,
            "route_type":       "bus",
        }

        logging.info(f"  Generating poem for {route_id}…")
        ok = _generate_poem_with_backoff(poetry_endpoint, payload, route_id)
        if ok:
            succeeded += 1
        else:
            failed += 1

        # Small courtesy delay between requests to avoid hammering the API
        time.sleep(2)

    logging.info(
        f"🎭  Daily poem generation complete — "
        f"{succeeded} succeeded, {failed} failed out of {len(routes)} routes."
    )

    if failed > 0:
        # Surface failures to Azure Functions monitoring without killing the run
        logging.warning(f"⚠️  {failed} route(s) failed poem generation — check logs above.")


# ---------------------------------------------------------------------------
# Function 2 — Stream regeneration (every 8 hours: 00:00 / 08:00 / 16:00 UTC)
# ---------------------------------------------------------------------------

@app.timer_trigger(
    schedule=os.getenv("STREAM_REGEN_SCHEDULE", "0 0 */8 * * *"),
    arg_name="timer",
    run_on_startup=os.getenv("STREAM_RUN_ON_STARTUP", "false").lower() == "true",
    use_monitor=True,   # persist schedule state so a missed run fires on restart
)
def regenerate_stream(timer: func.TimerRequest) -> None:
    """
    Regenerate the MARTA Poetry radio stream and upload it to blob storage.
    Raises on any failure (including a failed upload) so the run shows as
    failed in the Functions monitor / Application Insights.
    """
    if timer.past_due:
        logging.warning("Timer is past due — running anyway.")

    _setup_backend_path()
    duration_min = int(os.getenv("STREAM_DURATION_MIN", "10"))
    logging.info(f"🎙  Stream regeneration starting ({duration_min} min)…")

    from stream_generator import build_stream
    result = build_stream(
        target_minutes=duration_min,
        output_dir=Path(tempfile.gettempdir()) / "marta-streams",
        require_upload=True,
        keep_local=False,
    )
    meta = result.get("meta", {})
    logging.info(
        f"✅  Stream uploaded: {meta.get('poem_count')} poems, "
        f"{meta.get('duration_sec')}s, source={meta.get('poem_source')}"
    )
