# MARTA Poetry — Azure Functions custom container
#
# The stream generator needs native pieces a code-only Python Function app
# can't install: libfluidsynth (pyfluidsynth), ffmpeg (pydub MP3 export) and
# the TimGM6mb General MIDI soundfont. Build from the REPO ROOT so the backend
# modules can be copied in:
#
#   docker build -f functions/Dockerfile -t marta-poetry-functions .

FROM mcr.microsoft.com/azure-functions/python:4-python3.11

ENV AzureWebJobsScriptRoot=/home/site/wwwroot \
    AzureFunctionsJobHost__Logging__Console__IsEnabled=true \
    PYTHONUNBUFFERED=1 \
    PYTHONDONTWRITEBYTECODE=1 \
    SF2_PATH=/usr/share/sounds/sf2/TimGM6mb.sf2

RUN apt-get update \
 && apt-get install -y --no-install-recommends fluidsynth timgm6mb-soundfont ffmpeg \
 && rm -rf /var/lib/apt/lists/*

COPY functions/requirements.txt /tmp/requirements.txt
RUN pip install --no-cache-dir -r /tmp/requirements.txt

# Function app
COPY functions/host.json functions/function_app.py /home/site/wwwroot/

# Backend modules the stream function imports (explicit list: no .env, no venv)
COPY backend/stream_generator.py backend/stream_uploader.py backend/config.py \
     /home/site/wwwroot/backend/
COPY backend/services/__init__.py backend/services/cosmos_db_client.py \
     /home/site/wwwroot/backend/services/
COPY backend/data/route_personalities.json backend/data/character_profiles.json \
     backend/data/poetry_graph.json \
     /home/site/wwwroot/backend/data/
