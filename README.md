# Pronote+

Application iPhone indépendante du Redmi pour la connexion directe à Pronote. Le client natif utilise le protocole non officiel de Pronote. Il s’appuie sur la documentation publique de [pronotepy](https://github.com/bain3/pronotepy) et de son [protocole](https://github.com/bain3/pronotepy/blob/master/PRONOTE%20protocol.md).

## Installation

Télécharger l’artefact **PronotePlus-Ksign** dans la dernière compilation réussie de [GitHub Actions](https://github.com/tatan8888/d-pot-pronote-plus/actions/workflows/build-ipa.yml), puis extraire `PronotePlus-Ksign.ipa`. Importer l’IPA dans Ksign et la signer avec un profil autorisé pour l’iPhone.

L’app et son extension utilisent le groupe `group.com.pronoteplus.app` pour partager les cours. Le profil de signature doit autoriser ce groupe et l’identifiant de l’extension. Si Ksign modifie les identifiants, il faut adapter le groupe et les profils en conséquence. Une signature sans cette capacité peut empêcher le widget de fonctionner. L’IPA est pré-signée localement sans certificat Apple pour conserver les capacités à re-signer.

## Connexion

Dans **Réglages → Configurer Pronote**, choisir le QR Pronote, l’adresse HTTPS de l’espace élève avec les identifiants Pronote, ou l’ENT. Le QR et son PIN sont traités sur l’iPhone. Les données de connexion sont conservées dans le trousseau. Un QR expiré ou déjà utilisé doit être régénéré.

Pour l’ENT, ouvrir le portail officiel dans le navigateur intégré, se connecter puis ouvrir Pronote. La compatibilité dépend du système d’authentification de l’établissement. Certaines connexions SSO peuvent nécessiter un nouveau passage par le portail. Les codes privés propres à Flashring ne disposent pas d’un échange documenté avec cette app. Un lien direct Pronote ou un QR Pronote reste utilisable.

Le serveur Android reste une option dans les méthodes de connexion. Il n’est pas nécessaire pour les modes directs.

## Écran verrouillé et notifications

Après connexion, autoriser les notifications dans les réglages de l’app. Les alertes locales sont produites quand l’app actualise les données. iOS décide des horaires d’actualisation en arrière-plan et peut les retarder.

Ajouter **Prochains cours** à l’écran verrouillé depuis le menu de personnalisation de l’iPhone. L’activité en direct se lance depuis l’accueil. Les données du widget proviennent de la dernière synchronisation. Une activité devient périmée à la fin du cours si l’app ne peut pas la mettre à jour.

Pour des notifications push APNs, lancer manuellement le workflow avec `enable_push` activé. Utiliser un profil Apple autorisant les notifications push et un serveur personnel configuré avec une clé APNs, le bon identifiant d’application et `APNS_USE_SANDBOX=false` pour la production. Activer ensuite le mode serveur et les push dans les réglages. La clé APNs reste sur le serveur. Apple exige un profil adapté et un serveur émetteur pour ce mode.

## Apparence

Les réglages proposent Frutiger Aero, Royal et Nuit polaire, une couleur personnalisée, un fond depuis Photos, les animations et trois icônes. Les icônes alternatives sont soumises aux possibilités de la signature.

## Vérifications

Le workflow compile l’app et son extension, vérifie la structure de l’IPA et exécute un contrôle du protocole sur le compte de démonstration public. Un échec du site de démonstration ne bloque pas la compilation. La connexion à un établissement et l’installation doivent être testées sur un iPhone compatible.

Les tests du serveur facultatif se lancent depuis `backend` avec `python -m pytest -q`.
