# Pronote+

Application iOS native (SwiftUI) + serveur Python (FastAPI & `pronotepy`) fonctionnant sur Android Termux, avec notifications push APNs et compilation `.ipa` via GitHub Actions.

## Architecture

- `backend/` : API FastAPI sécurisée par Bearer Token, SQLite (historique + déduplication des notifications), poller asynchrone `pronotepy` (QR code + rotation automatique des tokens) et client APNs HTTP/2.
- `ios/` : Application SwiftUI native (Accueil, Notes avec graphique Swift Charts, Emploi du temps, Notifications, Scanner QR code).
- `.github/workflows/build-ipa.yml` : Compilation et signature du `.ipa` sur `macos-latest` avec XcodeGen.

## 1. Lancer le serveur sur Android (Termux)

1. Installez **Tailscale** sur votre Android et votre iPhone (même compte) pour relier les deux appareils de manière privée sans exposer l'API sur Internet.
2. Dans Termux :
   ```bash
   cd pronote-plus/backend
   pip install -r requirements.txt
   cp .env.example .env
   # Éditez .env pour définir un API_TOKEN fort
   uvicorn app.main:app --host 0.0.0.0 --port 8000
   ```
3. Notez l'IP Tailscale de votre Android (ex. `100.x.y.z`) et votre `API_TOKEN`.

## 2. Compiler le `.ipa` sur GitHub Actions

Poussez ce dossier sur un dépôt GitHub privé, puis ajoutez ces **Secrets** dans `Settings > Secrets and variables > Actions` :
- `IOS_CERTIFICATE_BASE64` : votre certificat `.p12` encodé en Base64.
- `IOS_CERTIFICATE_PASSWORD` : le mot de passe du `.p12`.
- `IOS_PROVISION_PROFILE_BASE64` : votre profil `.mobileprovision` encodé en Base64.
- `APPLE_TEAM_ID` : votre Team ID Apple.

Lancez ensuite le workflow **Build Signed iOS IPA** et téléchargez l'artefact `PronotePlus-IPA`.
