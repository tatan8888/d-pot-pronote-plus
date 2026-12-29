# Pronote+

Application SwiftUI pour iPhone et serveur personnel Python utilisant la bibliothèque non officielle [pronotepy](https://github.com/bain3/pronotepy). Le serveur récupère les données de votre compte et détecte les changements. L’application affiche les notes, les cours, les devoirs et l’historique des alertes.

## Installer sur iOS 26.1 avec Ksign

1. Ouvrir [les exécutions GitHub Actions](https://github.com/tatan8888/d-pot-pronote-plus/actions/workflows/build-ipa.yml) et choisir une exécution réussie de **Build iOS IPA for Ksign**.
2. Télécharger l’artefact **PronotePlus-Ksign**, décompresser le ZIP dans Fichiers et récupérer `PronotePlus-unsigned.ipa`.
3. Importer cette IPA dans Ksign, signer avec un certificat et un profil valides pour cet iPhone, puis lancer l’installation. Si iOS le demande, vérifier le développeur dans Réglages > Général > VPN et gestion de l’appareil.

L’IPA est fournie sans signature pour permettre à Ksign de la signer. Un certificat valide et une méthode d’installation compatible restent nécessaires. Le précédent artefact contenait un profil limité à un seul appareil. Son installation sur un autre appareil pouvait échouer. La cause exacte sur votre iPhone reste à vérifier.

## Démarrer le serveur sur Android

Une installation guidée est disponible dans `tools/install_termux.sh`. Sur le Redmi, placer ce script et l’archive du serveur dans Téléchargements sous les noms `install_termux.sh` et `PronotePlus-backend-8765.zip`. Dans une nouvelle session Termux, lancer `termux-setup-storage`, autoriser le stockage, puis `bash ~/storage/downloads/install_termux.sh`. Le script installe les dépendances dans un environnement séparé, crée une clé privée et démarre le serveur sur le port 8765. Il conserve un fichier `.env` existant.

Télécharger l’artefact **PronotePlus-Android** de la même exécution et extraire le ZIP extérieur puis `PronotePlus-backend.zip` dans le stockage privé de Termux. Une copie des sources se trouve aussi dans `backend/`.

Dans Termux, depuis le dossier extrait, installer Python et les dépendances.

```bash
pkg update
pkg install python python-cryptography unzip
python -m pip install -r requirements.txt
cp .env.example .env
python -c 'import secrets; print(secrets.token_urlsafe(32))'
```

Modifier `.env` pour mettre la valeur aléatoire dans `API_TOKEN`. Garder cette valeur privée. Si une dépendance exige une compilation, installer les outils demandés par Termux ou utiliser une version Python compatible.

```bash
uvicorn app.main:app --host 0.0.0.0 --port 8765
```

Ne pas exposer ce port sur Internet. Installer Tailscale sur les deux appareils avec le même réseau privé et vérifier que l’iPhone peut joindre l’adresse Tailscale du Redmi. Le serveur doit rester en fonctionnement. Android peut suspendre Termux en arrière-plan.

## Connecter l’application

Dans les réglages de Pronote+, saisir l’URL `http://ADRESSE_TAILSCALE_DU_REDMi:8765` et le même `API_TOKEN`. Tester le serveur. Dans Pronote, générer un QR de connexion et son PIN. Scanner le QR depuis un autre écran ou sélectionner une capture dans Photos, puis saisir le PIN. Les données de connexion Pronote sont conservées sur le serveur dans `data/credentials.json`. Ne pas partager ce fichier ni le publier.

## Alertes

Le serveur vérifie Pronote toutes les 300 secondes par défaut et conserve les changements dans SQLite. L’app consulte cet historique au premier plan et peut demander une actualisation en arrière-plan. Autoriser les notifications dans iOS. Le système décide quand exécuter les actualisations en arrière-plan. Les alertes peuvent donc être retardées, notamment si l’app a été fermée de force.

Les notifications push APNs immédiates nécessitent un identifiant d’application et un profil autorisant la capacité push, ainsi qu’une clé APNs côté serveur. Une signature Ksign ordinaire ne garantit pas cette capacité. Cette version utilise les notifications locales et ne demande pas de jeton APNs.

## Développement

```bash
cd backend
python -m pytest -q
```

La compilation iOS est réalisée sur macOS par GitHub Actions avec XcodeGen. Un test sur iPhone reste nécessaire pour confirmer la signature, l’installation et la connexion à votre établissement.
