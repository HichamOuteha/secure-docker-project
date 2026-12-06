#!/bin/bash

################################################################################
# SCRIPT DE TEST DES VULNÉRABILITÉS - Démonstration version AVANT
#
# Description : Démontre les 21 vulnérabilités de la version non sécurisée
# Usage : ./tests/test-vulnerabilities.sh
#
# ⚠️ À USAGE PÉDAGOGIQUE UNIQUEMENT - Version volontairement vulnérable
################################################################################

set -uo pipefail

# Codes couleur
readonly RED='\033[0;31m'
readonly YELLOW='\033[1;33m'
readonly BLUE='\033[0;34m'
readonly GREEN='\033[0;32m'
readonly NC='\033[0m'

VULN_FRONTEND_PORT="${VULN_FRONTEND_PORT:-8000}"
VULN_BACKEND_PORT="${VULN_BACKEND_PORT:-3000}"
VULN_BACKEND_CONTAINER="demo-vuln-backend"

VULNS_FOUND=0

################################################################################
# FONCTIONS
################################################################################

vuln_found() {
    VULNS_FOUND=$((VULNS_FOUND + 1))
    echo -e "${RED}[VULN #$VULNS_FOUND]${NC} $1"
    echo -e "${YELLOW}         $2${NC}"
}

section() {
    echo -e "\n${BLUE}═══════════════════════════════════════════════════════${NC}"
    echo -e "${BLUE}  $1${NC}"
    echo -e "${BLUE}═══════════════════════════════════════════════════════${NC}\n"
}

################################################################################
# TESTS DES VULNÉRABILITÉS
################################################################################

test_vuln_containers() {
    section "1. VULNÉRABILITÉS CONTENEURS"
    
    # Vuln 1 : Root
    local uid=$(docker exec $VULN_BACKEND_CONTAINER id -u 2>/dev/null || echo "error")
    if [[ "$uid" == "0" ]]; then
        vuln_found "Exécution en root (UID 0)" \
                   "Impact : Élévation de privilèges, accès hôte"
    fi
    
    # Vuln 2 : Filesystem writable
    if docker exec $VULN_BACKEND_CONTAINER touch /app/backdoor.sh 2>/dev/null; then
        vuln_found "Filesystem writable" \
                   "Impact : Persistence malware, modification code"
        docker exec $VULN_BACKEND_CONTAINER rm /app/backdoor.sh 2>/dev/null || true
    fi
    
    # Vuln 3 : Aucune limite ressources
    local mem=$(docker inspect $VULN_BACKEND_CONTAINER 2>/dev/null | jq '.[0].HostConfig.Memory' 2>/dev/null || echo "0")
    if [[ "$mem" == "0" ]]; then
        vuln_found "Aucune limite mémoire" \
                   "Impact : OOM, déni de service, crash hôte"
    fi
    
    # Vuln 4 : Port debug exposé
    if docker ps | grep "$VULN_BACKEND_CONTAINER" | grep -q "9229"; then
        vuln_found "Port debug Node.js exposé (9229)" \
                   "Impact : Remote code execution, inspection mémoire"
    fi
    
    # Vuln 5 : Image complète (Debian)
    local image_size=$(docker images demo-vuln-backend:1.0 --format "{{.Size}}" | sed 's/MB//' | cut -d'.' -f1)
    if [[ $image_size -gt 500 ]]; then
        vuln_found "Image volumineuse (${image_size}MB > 500MB)" \
                   "Impact : Surface d'attaque élevée, 100+ CVE"
    fi
}

test_vuln_secrets() {
    section "2. VULNÉRABILITÉS SECRETS"
    
    # Vuln 6 : Secret JWT faible
    local jwt_secret=$(docker exec $VULN_BACKEND_CONTAINER env 2>/dev/null | grep "JWT_SECRET" || echo "")
    if echo "$jwt_secret" | grep -q "JWT_SECRET=secret"; then
        vuln_found "Secret JWT faible (8 caractères)" \
                   "Impact : Brute force JWT en quelques minutes"
    fi
    
    # Vuln 7 : Secret Stripe dans l'image frontend
    if trivy image --scanners secret demo-vuln-frontend:1.0 2>/dev/null | grep -q "sk_live_"; then
        vuln_found "Secret Stripe hardcodé dans l'image frontend" \
                   "Impact : Vol de credentials de paiement"
    fi
}

test_vuln_injection() {
    section "3. VULNÉRABILITÉS INJECTION"
    
    local api_url="http://localhost:$VULN_BACKEND_PORT/api"
    
    # Vuln 8 : SQL Injection (bypass auth)
    echo -e "${YELLOW}[TEST]${NC} SQL Injection : admin' OR '1'='1' --"
    local response=$(curl -s -X POST "$api_url/login" \
        -H "Content-Type: application/json" \
        -d '{"username":"admin'"'"' OR '"'"'1'"'"'='"'"'1'"'"' --","password":"x"}' 2>/dev/null || echo '{}')
    
    if echo "$response" | jq -e '.token' > /dev/null 2>&1; then
        vuln_found "SQL Injection réussie (bypass authentification)" \
                   "Impact : Accès admin sans credentials"
        echo -e "${GREEN}         Token obtenu : $(echo $response | jq -r '.token' | cut -c1-30)...${NC}"
    fi
    
    # Vuln 9 : Stack trace exposée
    echo -e "${YELLOW}[TEST]${NC} Information disclosure : stack trace"
    response=$(curl -s -X POST "$api_url/login" \
        -H "Content-Type: application/json" \
        -d '{bad json' 2>/dev/null || echo '{}')
    
    if echo "$response" | jq -e '.stack' > /dev/null 2>&1; then
        vuln_found "Stack trace exposée dans la réponse" \
                   "Impact : Information disclosure, aide au fuzzing"
    fi
    
    # Vuln 10 : Requête SQL exposée
    response=$(curl -s -X POST "$api_url/login" \
        -H "Content-Type: application/json" \
        -d '{"username":"test","password":"wrong"}' 2>/dev/null || echo '{}')
    
    if echo "$response" | jq -e '.sql' > /dev/null 2>&1; then
        vuln_found "Requête SQL exposée dans la réponse d'erreur" \
                   "Impact : Aide à l'exploitation (structure DB)"
        echo -e "${GREEN}         SQL : $(echo $response | jq -r '.sql' | cut -c1-60)...${NC}"
    fi
}

test_vuln_auth() {
    section "4. VULNÉRABILITÉS AUTHENTIFICATION"
    
    local api_url="http://localhost:$VULN_BACKEND_PORT/api"
    
    # Vuln 11 : Mot de passe en clair
    echo -e "${YELLOW}[TEST]${NC} Mots de passe en clair dans la DB"
    response=$(curl -s "$api_url/profile" 2>/dev/null || echo '{}')
    
    if echo "$response" | jq -e '.users[0].password' | grep -qv "\\$2"; then
        vuln_found "Mots de passe en clair dans la base de données" \
                   "Impact : Fuite instantanée en cas de dump DB"
        echo -e "${GREEN}         Exemple : $(echo $response | jq -r '.users[0] | "\(.username):\(.password)"')${NC}"
    fi
    
    # Vuln 12 : Auth "optionnelle" (accès sans token)
    echo -e "${YELLOW}[TEST]${NC} Accès /api/profile sans authentification"
    response=$(curl -s "$api_url/profile" 2>/dev/null || echo '{}')
    
    if echo "$response" | jq -e '.users' > /dev/null 2>&1; then
        vuln_found "Authentification optionnelle : liste de tous les users sans token" \
                   "Impact : Fuite de données, énumération comptes"
        local user_count=$(echo "$response" | jq '.users | length')
        echo -e "${GREEN}         $user_count utilisateur(s) exposé(s)${NC}"
    fi
    
    # Vuln 13 : JWT sans expiration
    echo -e "${YELLOW}[TEST]${NC} JWT sans expiration"
    response=$(curl -s -X POST "$api_url/login" \
        -H "Content-Type: application/json" \
        -d '{"username":"admin","password":"admin123"}' 2>/dev/null || echo '{}')
    
    local token=$(echo "$response" | jq -r '.token' 2>/dev/null)
    if [[ -n "$token" ]] && [[ "$token" != "null" ]]; then
        local payload=$(echo "$token" | cut -d'.' -f2 | base64 -d 2>/dev/null || echo '{}')
        if ! echo "$payload" | jq -e '.exp' > /dev/null 2>&1; then
            vuln_found "JWT sans champ 'exp' (pas d'expiration)" \
                       "Impact : Token valide indéfiniment, vol persistant"
        fi
    fi
}

test_vuln_network() {
    section "5. VULNÉRABILITÉS RÉSEAU"
    
    local api_url="http://localhost:$VULN_BACKEND_PORT/api"
    
    # Vuln 14 : CORS ouvert
    echo -e "${YELLOW}[TEST]${NC} CORS ouvert à tous"
    local cors=$(curl -sI "$api_url/info" -H "Origin: http://evil.com" 2>/dev/null | grep -i "access-control-allow-origin" || echo "")
    
    if echo "$cors" | grep -q "*"; then
        vuln_found "CORS ouvert à toutes les origines (*)" \
                   "Impact : Requêtes cross-origin malveillantes"
    fi
    
    # Vuln 15 : Pas de rate limiting
    echo -e "${YELLOW}[TEST]${NC} Brute force sans rate limiting"
    local blocked=false
    for i in {1..20}; do
        response=$(curl -s -w "%{http_code}" -o /dev/null -X POST "$api_url/login" \
            -H "Content-Type: application/json" \
            -d '{"username":"admin","password":"wrong"}' 2>/dev/null || echo "000")
        
        if [[ "$response" == "429" ]]; then
            blocked=true
            break
        fi
    done
    
    if [[ "$blocked" == false ]]; then
        vuln_found "Aucun rate limiting (20 tentatives sans blocage)" \
                   "Impact : Brute force illimité, déni de service"
    fi
    
    # Vuln 16 : 3 ports exposés
    local port_count
    port_count=$(docker ps --filter "name=$VULN_BACKEND_CONTAINER" --format '{{.Ports}}' | grep -o '[0-9]\+->' | sort -u | wc -l)
    if [[ $port_count -ge 3 ]]; then
        vuln_found "$port_count ports exposés (surface d'attaque)" \
                   "Impact : Multiples vecteurs d'attaque"
    fi
}

test_vuln_validation() {
    section "6. VULNÉRABILITÉS VALIDATION"
    
    local api_url="http://localhost:$VULN_BACKEND_PORT/api"
    
    # Vuln 17 : Pas de validation Joi (XSS)
    echo -e "${YELLOW}[TEST]${NC} XSS via username"
    response=$(curl -s -X POST "$api_url/register" \
        -H "Content-Type: application/json" \
        -d '{"username":"<script>alert(1)</script>","password":"password123"}' 2>/dev/null || echo '{}')
    
    if echo "$response" | jq -e '.message' | grep -q "ok"; then
        vuln_found "Pas de validation : XSS accepté dans username" \
                   "Impact : Stored XSS, vol de session"
    fi
    
    # Vuln 18 : Payload volumineux accepté
    echo -e "${YELLOW}[TEST]${NC} Payload > 1MB accepté"
    local large_payload=$(printf 'A%.0s' {1..1000000})
    response=$(curl -s -w "%{http_code}" -o /dev/null --max-time 5 -X POST "$api_url/register" \
        -H "Content-Type: application/json" \
        -d "{\"username\":\"test\",\"password\":\"$large_payload\"}" 2>/dev/null || echo "000")
    
    if [[ "$response" == "200" ]] || [[ "$response" == "201" ]]; then
        vuln_found "Payload > 1MB accepté (DoS)" \
                   "Impact : Saturation mémoire, déni de service"
    fi
}

test_vuln_headers() {
    section "7. VULNÉRABILITÉS HEADERS HTTP"
    
    local url="http://localhost:$VULN_FRONTEND_PORT/"
    
    # Vuln 19 : Aucun header de sécurité
    local headers=$(curl -sI "$url" 2>/dev/null)
    
    if ! echo "$headers" | grep -iq "x-frame-options"; then
        vuln_found "X-Frame-Options absent (clickjacking)" \
                   "Impact : Attaque clickjacking, vol de clics"
    fi
    
    if ! echo "$headers" | grep -iq "content-security-policy"; then
        vuln_found "Content-Security-Policy absent (XSS)" \
                   "Impact : Injection scripts malveillants"
    fi
    
    if ! echo "$headers" | grep -iq "x-content-type-options"; then
        vuln_found "X-Content-Type-Options absent (MIME sniffing)" \
                   "Impact : Exécution contenu malveillant"
    fi
    
    # Vuln 20 : Version exposée
    if echo "$headers" | grep -i "server:" | grep -qE "[0-9]+\.[0-9]+"; then
        local version=$(echo "$headers" | grep -i "server:" | head -1)
        vuln_found "Version serveur exposée" \
                   "Impact : Ciblage exploits connus"
        echo -e "${GREEN}         $version${NC}"
    fi
}

################################################################################
# RÉSUMÉ
################################################################################

print_summary() {
    section "RÉSUMÉ DES VULNÉRABILITÉS TROUVÉES"
    
    echo -e "${RED}Total de vulnérabilités détectées : $VULNS_FOUND / 21${NC}"
    echo ""
    
    if [[ $VULNS_FOUND -ge 15 ]]; then
        echo -e "${RED}⚠️  SYSTÈME HAUTEMENT VULNÉRABLE ⚠️${NC}"
        echo -e "${YELLOW}Cette version est volontairement non sécurisée (démonstration AVANT)${NC}"
    fi
    
    echo ""
    echo -e "${BLUE}Comparaison avec la version sécurisée :${NC}"
    echo -e "  Version vulnérable : ${RED}$VULNS_FOUND vulnérabilités${NC}"
    echo -e "  Version sécurisée  : ${GREEN}0 vulnérabilité (43 mesures actives)${NC}"
    echo ""
}

################################################################################
# MAIN
################################################################################

main() {
    echo -e "${BLUE}"
    cat <<'EOF'
╔════════════════════════════════════════════════════════════════╗
║                                                                ║
║     TESTS DES VULNÉRABILITÉS - 21 Défauts Intentionnels      ║
║                                                                ║
║     Version Vulnérable (demo-vuln-*)                          ║
║                                                                ║
║     ⚠️  À USAGE PÉDAGOGIQUE UNIQUEMENT ⚠️                     ║
║                                                                ║
╚════════════════════════════════════════════════════════════════╝
EOF
    echo -e "${NC}\n"
    
    # Vérification que la version vulnérable est active
    if ! docker ps | grep -q "$VULN_BACKEND_CONTAINER"; then
        echo -e "${RED}[ERREUR]${NC} Conteneur $VULN_BACKEND_CONTAINER non actif"
        echo "Lancez d'abord : cd app/vuln && docker compose up -d"
        exit 1
    fi
    
    # Attente démarrage
    echo -e "${YELLOW}Attente du démarrage complet (10s)...${NC}"
    sleep 10
    
    # Exécution des tests
    test_vuln_containers
    test_vuln_secrets
    test_vuln_injection
    test_vuln_auth
    test_vuln_network
    test_vuln_validation
    test_vuln_headers
    
    # Résumé
    print_summary
}

main "$@"
