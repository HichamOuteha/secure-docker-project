# Corrections appliquées (vérification du projet)

| # | Fichier | Problème constaté | Correction |
|---|---|---|---|
| 1 | secure-docker.sh | Secret JWT créé en `root:root` mode 400 : illisible par l'UID 10001, le backend s'arrête au démarrage et le frontend n'est jamais lancé (`depends_on: service_healthy`) | `chown 10001:10001` + mode 400 ; secret conservé s'il existe (idempotent) |
| 2 | secure-docker.sh | `--all` durcissait le démon Docker AVANT l'audit « avant » : l'état d'origine était faussé | Durcissement déplacé dans `deploy_secure`, après l'arrêt de la pile vulnérable |
| 3 | secure-docker.sh | `audit_vulnerable` ne faisait que `docker compose build` : conteneurs jamais démarrés, donc pas d'inspect, d'en-têtes, de ports ni de tests d'attaque « avant » | Pile vulnérable démarrée ; relevés inspect, en-têtes, ports, nmap identiques à l'« après » |
| 4 | secure-docker.sh | Dépendances « vulnérables » à jour (express 4.21, jsonwebtoken 9, vite 6) : `npm audit` « avant » ≈ 0 | Versions anciennes épinglées (express 4.17.1, jsonwebtoken 8.5.1, lodash 4.17.20, minimist 1.2.5, vite 5.0.0) |
| 5 | secure-docker.sh | Fausse clé `sk_live_SECRET_KEY_EXPOSED` non reconnue par les règles Trivy (underscores) | Clé factice alphanumérique au format Stripe |
| 6 | secure-docker.sh | `((errors++))` + `set -e` : arrêt au premier incrément | `errors=$((errors + 1))` |
| 7 | secure-docker.sh | `sleep 45` fixe | Attente active (`healthy` + HTTP) |
| 8 | secure-docker.sh | Installation Trivy/Hadolint/Bench : un échec réseau tuait le script ; Hadolint en `latest` | Replis et avertissements ; Hadolint v2.12.0 |
| 9 | secure-docker.sh | `daemon.json` : redémarrage à chaque lancement, sauvegarde multiple, glob invalide `[[ -f ...* ]]` | Fusion idempotente, sauvegarde unique, restauration automatique, ajout de `--rollback` |
| 10 | secure-docker.sh | `package-lock.json` généré avec npm de l'hôte, erreurs masquées | Génération dans un conteneur Node, arrêt explicite si absent |
| 11 | tests/test-security.sh | `set -e` + `((TESTS_TOTAL++))` : le script s'arrêtait au premier test | Compteurs `x=$((x + 1))`, `set -uo pipefail` |
| 12 | tests/test-vulnerabilities.sh | Erreur de syntaxe ligne 219 (le script ne se lançait pas) ; `.Ports` ne contient pas le nom du conteneur | Commande réécrite avec `--filter name=` |
| 13 | .gitignore | Ignorait `.dockerignore` (à versionner) | Ligne supprimée |

## Non corrigé (à savoir)
- **RAPPORT-TECHNIQUE.md** contient des résultats chiffrés (ex. « 23 → 0 CVE », « Docker Bench 91 % », « CIS 94 % », « 78 PASS ») qui n'ont jamais été mesurés. Remplacez-les par les valeurs réelles de `reports/` ; ne les publiez pas en l'état.
- Le « RÉSUMÉ DES MESURES » de `reports/security-report.txt` est un texte fixe : il ne prouve rien. Les preuves sont les sorties de `tests/test-security.sh` et `reports/`.
- Images référencées par tag (non épinglées par digest).
- Docker Bench « score » : `generate_report` ne l'extrait pas ; lire `reports/*/docker-bench-*.txt`.
- UFW n'est pas configuré par cette version du script.
