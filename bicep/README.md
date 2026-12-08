# Infrastructure (Bicep)

These templates describe everything in the `MartaPoetryRG` resource group as it runs today. They are mainly a record of the setup and a way to rebuild it. Day-to-day code deploys go through GitHub Actions (`.github/workflows/`), not through these templates.

| Module | Resources |
|---|---|
| `storage.bicep` | Storage account (`audio` and `streams` blob containers) |
| `cosmosdb.bicep` | Cosmos DB `martadb` / `PoetryDatabase` (400 RU/s shared): `poems`, `routes`, `personalities`, `graph` |
| `openai-service.bicep` | Azure AI Services `marta-openai`, project `transit-poems`, deployments `gpt-5.4-mini` and `gpt-4o` |
| `container-registry.bicep` | ACR `martapoetryacr` (Basic) for the stream Function image |
| `monitoring.bicep` | Application Insights `marta-poetry-stream` |
| `app-service.bicep` | Plan `marta-poetry-plan-linux` (B1) and backend `marta-poetry-app` |
| `functions.bicep` | Plan `marta-poetry-stream-plan` (B2) and container Function app `marta-poetry-stream` |
| `keyvault.bicep` | Key Vault (access policies) and the secrets derived from other resources |
| `static-web-app.bicep` | Frontend `marta-poetry-frontend` (Free, eastus2) |
| `appsettings.bicep` | Helper: merges app settings into a site's existing settings |
| `resource-group.bicep` | Creates the resource group (subscription scope; only for a new environment) |

## Deploying

Always run a what-if first. It shows what would change and changes nothing:

```bash
export MARTA_ADMIN_OBJECT_ID=$(az ad signed-in-user show --query id -o tsv)
az deployment group what-if  -g MartaPoetryRG -p bicep/main.bicepparam
az deployment group create   -g MartaPoetryRG -p bicep/main.bicepparam
```

On the current environment the what-if reports only Azure's read-only properties. The one real change is to the Key Vault access policies: it drops three identities that no longer exist.

## Things to know

- **App settings are merged, not replaced.** Settings the template doesn't list (for example `MACHINEKEY_DecryptionKey`, which the platform adds to the Function app) are kept. Removing a setting from the template does not delete it from the site.
- **Key Vault access policies are replaced.** Every identity that needs vault access has to be listed in `keyvault.bicep`.
- **Secrets set by hand.** These aren't derived from resources in the template, so the template references them but never writes them. After building a new environment, set them in the vault:
  - `AzureOpenAiApiKey`, `AzureOpenAiEndpoint`, `AzureOpenAiApiVersion`, `AzureOpenAiDeploymentName` (currently `gpt-5.4-mini`)
  - `OpenAiApiKey` (OpenAI TTS)
  - `MapboxAccessToken`, `RailRtApiKey`
- **Function image.** The template points the Function app at `marta-poetry-functions:latest`. The deploy workflow pushes both the commit-SHA tag and `latest`, so a redeploy keeps the newest image.
- **Role assignments.** `main.bicepparam` lists the GUIDs of the existing assignments so a redeploy matches them instead of failing with `RoleAssignmentExists`. A new environment can leave `roleAssignmentNames` empty.
- **Not managed here:**
  - The GitHub deploy app registration `marta-poetry-github-deploy` and its federated credential, which are Entra ID objects. Its role assignments are managed here.
  - The Log Analytics workspace, which lives in `DefaultResourceGroup-EUS`.
  - The retired `o4-mini` deployments.
