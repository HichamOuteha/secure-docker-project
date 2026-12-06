#!/bin/bash

################################################################################
# SCRIPT DE TEST DE SÉCURITÉ - Validation des 43 mesures
#
# Description : Teste automatiquement toutes les mesures de sécurité
# Usage : ./tests/test-security.sh [--vulnerable | --secure | --all]
#
# Auteur : DevSecOps Engineer
################################################################################

set -uo pipefail

# Codes couleur
readonly GREEN='\033[0;32m'
readonly RED='\033[0;31m'
readonly YELLOW='\033[1;33m'
readonly BLUE='\033[0;34m'
readonly NC='\033[0m'

# Compteurs
TESTS_PASSED=0
TESTS_FAILED=0
TESTS_TOTAL=0

# Configuration
SECURE_FRONTEND_PORT="${SECURE_FRONTEND_PORT:-8080}"
SECURE_BACKEND_CONTAINER="demo-secure-backend"
SECURE_FRONTEND_CONTAINER="demo-secure-frontend"
VULN_FRONTEND_PORT="${VULN_FRONTEND_PORT:-8000}"
VULN_BACKEND_PORT="${VULN_BACKEND_PORT:-3000}"

################################################################################
# FONCTIONS UTILITAIRES
################################################################################

test_start() {
    TESTS_TOTAL=$((TESTS_TOTAL + 1))
    echo -e "\n${BLUE}[TEST $TESTS_TOTAL]${NC} $1"
}

test_pass() {
    TESTS_PASSED=$((TESTS_PASSED + 1))
    echo -e "${GREEN}✓ PASS${NC} $1"
}

test_fail() {
    TESTS_FAILED=$((TESTS_FAILED + 1))
    echo -e "${RED}✗ FAIL${NC} $1"
}

test_info() {
    echo -e "${YELLOW}ℹ INFO${NC} $1"
}

section() {
    echo -e "\n${BLUE}═══════════════════════════════════════════════════════${NC}"
    echo -e "${BLUE}  $1${NC}"
    echo -e "${BLUE}═══════════════════════════════════════════════════════${NC}"
}

################################################################################
# TESTS - CONTENEURS (10 mesures)
################################################################################

test_containers() {
    section "1. TESTS DES CONTENEURS (10 mesures)"
    
    # Test 1 : User non-root
    test_start "User non-root (UID 10001 backend, 101 frontend)"
    local backend_uid=$(docker exec $SECURE_BACKEND_CONTAINER id -u 2>/dev/null || echo "error")
    local frontend_uid=$(docker exec $SECURE_FRONTEND_CONTAINER id -u 2>/dev/null || echo "error")
    
    if [[ "$backend_uid" == "10001" ]] && [[ "$frontend_uid" == "101" ]]; then
        test_pass "Backend UID=$backend_uid, Frontend UID=$frontend_uid"
    else
        test_fail "Backend UID=$backend_uid (attendu 10001), Frontend UID=$frontend_uid (attendu 101)"
    fi
    
    # Test 2 : Filesystem read-only
    test_start "Filesystem en lecture seule"
    if docker exec $SECURE_BACKEND_CONTAINER touch /test.txt 2>&1 | grep -q "Read-only file system"; then
        test_pass "Écriture bloquée sur /"
    else
        test_fail "Filesystem writable"
    fi
    
    # Test 3 : Écriture possible dans /tmp (tmpfs)
    test_start "tmpfs /tmp writable"
    if docker exec $SECURE_BACKEND_CONTAINER touch /tmp/test.txt 2>/dev/null; then
        test_pass "/tmp est writable (tmpfs)"
        docker exec $SECURE_BACKEND_CONTAINER rm /tmp/test.txt 2>/dev/null || true
    else
        test_fail "/tmp non writable"
    fi
    
    # Test 4 : Capabilities dropped
    test_start "Capabilities dropped (ALL)"
    local caps=$(docker inspect $SECURE_BACKEND_CONTAINER 2>/dev/null | jq -r '.[0].HostConfig.CapDrop[]' 2>/dev/null)
    if [[ "$caps" == "ALL" ]]; then
        test_pass "CapDrop = [ALL]"
    else
        test_fail "CapDrop = $caps"
    fi
    
    # Test 5 : no-new-privileges
    test_start "no-new-privileges activé"
    if docker inspect $SECURE_BACKEND_CONTAINER 2>/dev/null | grep -q "no-new-privileges:true"; then
        test_pass "no-new-privileges:true"
    else
        test_fail "no-new-privileges non trouvé"
    fi
    
    # Test 6 : Limite mémoire
    test_start "Limite mémoire (256M backend, 128M frontend)"
    local backend_mem=$(docker inspect $SECURE_BACKEND_CONTAINER 2>/dev/null | jq '.[0].HostConfig.Memory' 2>/dev/null || echo "0")
    local frontend_mem=$(docker inspect $SECURE_FRONTEND_CONTAINER 2>/dev/null | jq '.[0].HostConfig.Memory' 2>/dev/null || echo "0")
    
    # 256M = 268435456 bytes
    if [[ "$backend_mem" == "268435456" ]] && [[ "$frontend_mem" == "134217728" ]]; then
        test_pass "Backend 256M, Frontend 128M"
    else
        test_fail "Backend ${backend_mem}B, Frontend ${frontend_mem}B"
    fi
    
    # Test 7 : Limite CPU
    test_start "Limite CPU (0.5)"
    local backend_cpu=$(docker inspect $SECURE_BACKEND_CONTAINER 2>/dev/null | jq '.[0].HostConfig.NanoCpus' 2>/dev/null || echo "0")
    # 0.5 CPU = 500000000 nanocpus
    if [[ "$backend_cpu" == "500000000" ]]; then
        test_pass "Backend 0.5 CPU"
    else
        test_fail "Backend CPU=${backend_cpu} nanocpus"
    fi
    
    # Test 8 : Limite PIDs (fork bomb protection)
    test_start "Limite PIDs (100 backend)"
    local pids_limit=$(docker inspect $SECURE_BACKEND_CONTAINER 2>/dev/null | jq '.[0].HostConfig.PidsLimit' 2>/dev/null || echo "0")
    if [[ "$pids_limit" == "100" ]]; then
        test_pass "PidsLimit = 100"
    else
        test_fail "PidsLimit = $pids_limit"
    fi
    
    # Test 9 : Fork bomb réellement bloqué
    test_start "Fork bomb bloquée par pids_limit"
    if docker exec $SECURE_BACKEND_CONTAINER sh -c ':(){ :|:& };:' 2>&1 | grep -q "can't fork"; then
        test_pass "Fork bomb bloquée"
    else
        test_fail "Fork bomb non bloquée"
    fi
    
    # Test 10 : Container non privilégié
    test_start "Conteneur non privilégié"
    local privileged=$(docker inspect $SECURE_BACKEND_CONTAINER 2>/dev/null | jq '.[0].HostConfig.Privileged' 2>/dev/null || echo "null")
    if [[ "$privileged" == "false" ]]; then
        test_pass "Privileged = false"
    else
        test_fail "Privileged = $privileged"
    fi
}

################################################################################
# TESTS - RÉSEAU (3 mesures)
################################################################################

test_network() {
    section "2. TESTS RÉSEAU (3 mesures)"
    
    # Test 11 : Backend sur réseau interne
    test_start "Backend sur réseau interne isolé"
    if docker network inspect secure_backnet 2>/dev/null | jq -e '.[0].Internal == true' > /dev/null 2>&1; then
        test_pass "Réseau backnet est interne (Internal=true)"
    else
        test_fail "Réseau backnet n'est pas interne"
    fi
    
    # Test 12 : Frontend seul port publié
    test_start "Frontend seul port publié (8080)"
    local exposed_ports=$(docker ps --format '{{.Names}} {{.Ports}}' | grep secure)
    if echo "$exposed_ports" | grep -q "$SECURE_FRONTEND_PORT" && ! echo "$exposed_ports" | grep -q "3000->"; then
        test_pass "Seul le port $SECURE_FRONTEND_PORT est exposé"
    else
        test_fail "Ports exposés : $exposed_ports"
    fi
    
    # Test 13 : Backend non joignable directement depuis l'hôte
    test_start "Backend non joignable directement (réseau interne)"
    if ! curl -s --connect-timeout 2 http://backend:3000/api/health > /dev/null 2>&1; then
        test_pass "Backend non joignable directement"
    else
        test_fail "Backend joignable directement"
    fi
}

################################################################################
# TESTS - IMAGES (8 mesures)
################################################################################

test_images() {
    section "3. TESTS IMAGES DOCKER (8 mesures)"
    
    # Test 14 : Taille des images (Alpine minimal)
    test_start "Taille des images (Alpine < 150MB)"
    local backend_size=$(docker images demo-secure-backend:1.0 --format "{{.Size}}" | sed 's/MB//')
    local frontend_size=$(docker images demo-secure-frontend:1.0 --format "{{.Size}}" | sed 's/MB//')
    
    if (( $(echo "$backend_size < 150" | bc -l) )) && (( $(echo "$frontend_size < 150" | bc -l) )); then
        test_pass "Backend ${backend_size}MB, Frontend ${frontend_size}MB"
    else
        test_fail "Backend ${backend_size}MB, Frontend ${frontend_size}MB (attendu < 150MB)"
    fi
    
    # Test 15 : Pas de npm dans le backend final
    test_start "npm/yarn supprimés du backend"
    if ! docker exec $SECURE_BACKEND_CONTAINER which npm > /dev/null 2>&1; then
        test_pass "npm absent du backend"
    else
        test_fail "npm trouvé dans le backend"
    fi
    
    # Test 16 : Pas de sources .jsx dans frontend
    test_start "Pas de sources React dans l'image frontend"
    if ! docker exec $SECURE_FRONTEND_CONTAINER find /usr/share/nginx/html -name "*.jsx" 2>/dev/null | grep -q ".jsx"; then
        test_pass "Aucun fichier .jsx trouvé"
    else
        test_fail "Fichiers .jsx trouvés dans l'image"
    fi
    
    # Test 17 : HEALTHCHECK configuré
    test_start "HEALTHCHECK actif"
    local backend_health=$(docker inspect $SECURE_BACKEND_CONTAINER 2>/dev/null | jq -r '.[0].State.Health.Status' 2>/dev/null || echo "none")
    if [[ "$backend_health" == "healthy" ]]; then
        test_pass "Backend health status = healthy"
    else
        test_fail "Backend health status = $backend_health"
    fi
    
    # Test 18 : Multi-stage build (vérification layers)
    test_start "Build multi-stage (layers < 15)"
    local layers=$(docker history demo-secure-backend:1.0 2>/dev/null | wc -l)
    if [[ $layers -lt 15 ]]; then
        test_pass "$layers layers (multi-stage efficace)"
    else
        test_fail "$layers layers (attendu < 15)"
    fi
    
    # Test 19 : User défini dans l'image
    test_start "USER défini dans Dockerfile"
    local user_config=$(docker inspect demo-secure-backend:1.0 2>/dev/null | jq -r '.[0].Config.User' 2>/dev/null || echo "")
    if [[ "$user_config" == "10001:10001" ]]; then
        test_pass "USER 10001:10001 dans l'image"
    else
        test_fail "USER=$user_config (attendu 10001:10001)"
    fi
    
    # Test 20 : Scan Trivy CRITICAL = 0
    test_start "Scan Trivy : 0 vulnérabilités CRITICAL"
    local critical_vulns=$(trivy image --severity CRITICAL --format json demo-secure-backend:1.0 2>/dev/null | jq '[.Results[]?.Vulnerabilities[]? | select(.Severity=="CRITICAL")] | length' 2>/dev/null || echo "unknown")
    if [[ "$critical_vulns" == "0" ]]; then
        test_pass "0 vulnérabilités CRITICAL"
    else
        test_fail "$critical_vulns vulnérabilités CRITICAL trouvées"
    fi
    
    # Test 21 : Hadolint sans erreurs majeures
    test_start "Hadolint : pas d'erreurs critiques"
    if hadolint app/secure/backend/Dockerfile 2>&1 | grep -qE "DL3[0-9]{3}.*error"; then
        test_fail "Erreurs Hadolint trouvées"
    else
        test_pass "Pas d'erreurs Hadolint critiques"
    fi
}

################################################################################
# TESTS - AUTHENTIFICATION (6 mesures)
################################################################################

test_authentication() {
    section "4. TESTS AUTHENTIFICATION & DONNÉES (6 mesures)"
    
    local api_url="http://localhost:$SECURE_FRONTEND_PORT/api"
    
    # Test 22 : Création de compte avec mot de passe fort
    test_start "Création de compte (validation Joi)"
    local username="testuser$(date +%s)"
    local response=$(curl -s -X POST "$api_url/register" \
        -H "Content-Type: application/json" \
        -d "{\"username\":\"$username\",\"password\":\"SecurePass123456\"}" 2>/dev/null || echo '{"error":"timeout"}')
    
    if echo "$response" | jq -e '.message' > /dev/null 2>&1; then
        test_pass "Compte créé avec succès"
    else
        test_fail "Création compte échouée : $(echo $response | jq -r '.error' 2>/dev/null)"
    fi
    
    # Test 23 : Validation Joi - mot de passe trop court refusé
    test_start "Validation Joi : mot de passe < 12 caractères refusé"
    response=$(curl -s -X POST "$api_url/register" \
        -H "Content-Type: application/json" \
        -d '{"username":"shortpass","password":"short"}' 2>/dev/null || echo '{}')
    
    if echo "$response" | jq -e '.error' | grep -q "invalides"; then
        test_pass "Mot de passe court refusé"
    else
        test_fail "Mot de passe court accepté"
    fi
    
    # Test 24 : Login et obtention JWT
    test_start "Login et JWT avec expiration"
    response=$(curl -s -X POST "$api_url/login" \
        -H "Content-Type: application/json" \
        -d "{\"username\":\"$username\",\"password\":\"SecurePass123456\"}" 2>/dev/null || echo '{}')
    
    local token=$(echo "$response" | jq -r '.token' 2>/dev/null)
    if [[ -n "$token" ]] && [[ "$token" != "null" ]]; then
        test_pass "JWT obtenu : ${token:0:20}..."
        
        # Vérifier l'expiration dans le JWT
        local exp=$(echo "$token" | cut -d'.' -f2 | base64 -d 2>/dev/null | jq -r '.exp' 2>/dev/null || echo "0")
        local now=$(date +%s)
        local ttl=$((exp - now))
        if [[ $ttl -gt 0 ]] && [[ $ttl -lt 1000 ]]; then
            test_pass "JWT expire dans ${ttl}s (< 15min)"
        else
            test_fail "JWT expiration invalide : ${ttl}s"
        fi
    else
        test_fail "JWT non obtenu"
    fi
    
    # Test 25 : Accès ressource protégée avec JWT
    test_start "Accès route protégée avec JWT valide"
    response=$(curl -s "$api_url/profile" \
        -H "Authorization: Bearer $token" 2>/dev/null || echo '{}')
    
    if echo "$response" | jq -e '.id' > /dev/null 2>&1; then
        test_pass "Accès autorisé avec JWT"
    else
        test_fail "Accès refusé avec JWT valide"
    fi
    
    # Test 26 : Accès refusé sans JWT
    test_start "Accès route protégée sans JWT refusé"
    response=$(curl -s "$api_url/profile" 2>/dev/null || echo '{}')
    
    if echo "$response" | jq -e '.error' | grep -q "Authentification requise"; then
        test_pass "Accès refusé sans JWT"
    else
        test_fail "Accès autorisé sans JWT"
    fi
    
    # Test 27 : Injection SQL bloquée (requêtes paramétrées)
    test_start "Injection SQL bloquée"
    response=$(curl -s -X POST "$api_url/login" \
        -H "Content-Type: application/json" \
        -d '{"username":"admin'"'"' OR 1=1 --","password":"x"}' 2>/dev/null || echo '{}')
    
    if echo "$response" | jq -e '.error' | grep -q "invalides"; then
        test_pass "Injection SQL bloquée par validation Joi"
    else
        test_fail "Injection SQL non bloquée"
    fi
}

################################################################################
# TESTS - PROTECTION API (5 mesures)
################################################################################

test_api_protection() {
    section "5. TESTS PROTECTION API (5 mesures)"
    
    local api_url="http://localhost:$SECURE_FRONTEND_PORT/api"
    
    # Test 28 : Rate limiting sur login (5 tentatives max)
    test_start "Rate limiting : 5 tentatives max sur /login"
    local blocked=false
    for i in {1..10}; do
        response=$(curl -s -X POST "$api_url/login" \
            -H "Content-Type: application/json" \
            -d '{"username":"fakeuser","password":"fakepass123456"}' 2>/dev/null || echo '{}')
        
        if echo "$response" | jq -e '.error' | grep -q "Trop de tentatives"; then
            blocked=true
            test_pass "Bloqué après $i tentatives"
            break
        fi
        sleep 1
    done
    
    if [[ "$blocked" == false ]]; then
        test_fail "Rate limiting non effectif"
    fi
    
    # Test 29 : CORS restrictif
    test_start "CORS : origine non autorisée refusée"
    local cors_header=$(curl -sI "$api_url/info" \
        -H "Origin: http://evil.com" 2>/dev/null | grep -i "access-control-allow-origin" || echo "")
    
    if [[ -z "$cors_header" ]]; then
        test_pass "CORS refuse origin non whitelistée"
    else
        test_fail "CORS accepte origin non whitelistée : $cors_header"
    fi
    
    # Test 30 : Body size limité (10KB)
    test_start "Body size limité à 10KB"
    local large_payload=$(printf 'A%.0s' {1..15000})
    response=$(curl -s -w "%{http_code}" -o /dev/null -X POST "$api_url/register" \
        -H "Content-Type: application/json" \
        -d "{\"username\":\"test\",\"password\":\"$large_payload\"}" 2>/dev/null || echo "000")
    
    if [[ "$response" == "413" ]] || [[ "$response" == "400" ]]; then
        test_pass "Payload > 10KB refusé (HTTP $response)"
    else
        test_fail "Payload > 10KB accepté (HTTP $response)"
    fi
    
    # Test 31 : Helmet headers présents
    test_start "Helmet : headers de sécurité sur API"
    local helmet_headers=$(curl -sI "$api_url/info" 2>/dev/null | grep -iE "x-content-type-options|x-frame-options" | wc -l)
    
    if [[ $helmet_headers -ge 2 ]]; then
        test_pass "$helmet_headers headers Helmet trouvés"
    else
        test_fail "Headers Helmet manquants"
    fi
    
    # Test 32 : Erreurs génériques (pas de stack trace)
    test_start "Erreurs génériques : pas de stack trace"
    response=$(curl -s -X POST "$api_url/login" \
        -H "Content-Type: application/json" \
        -d '{invalid json' 2>/dev/null || echo '{}')
    
    if ! echo "$response" | jq -e '.stack' > /dev/null 2>&1; then
        test_pass "Pas de stack trace dans la réponse"
    else
        test_fail "Stack trace exposée"
    fi
}

################################################################################
# TESTS - HEADERS HTTP (6 mesures)
################################################################################

test_http_headers() {
    section "6. TESTS HEADERS HTTP (6 mesures)"
    
    local url="http://localhost:$SECURE_FRONTEND_PORT/"
    
    # Test 33 : Content-Security-Policy
    test_start "CSP : Content-Security-Policy strict"
    if curl -sI "$url" 2>/dev/null | grep -iq "content-security-policy.*default-src 'self'"; then
        test_pass "CSP présent avec default-src 'self'"
    else
        test_fail "CSP manquant ou invalide"
    fi
    
    # Test 34 : X-Frame-Options
    test_start "X-Frame-Options: DENY"
    if curl -sI "$url" 2>/dev/null | grep -iq "x-frame-options.*deny"; then
        test_pass "X-Frame-Options: DENY"
    else
        test_fail "X-Frame-Options manquant"
    fi
    
    # Test 35 : X-Content-Type-Options
    test_start "X-Content-Type-Options: nosniff"
    if curl -sI "$url" 2>/dev/null | grep -iq "x-content-type-options.*nosniff"; then
        test_pass "X-Content-Type-Options: nosniff"
    else
        test_fail "X-Content-Type-Options manquant"
    fi
    
    # Test 36 : Referrer-Policy
    test_start "Referrer-Policy: strict-origin-when-cross-origin"
    if curl -sI "$url" 2>/dev/null | grep -iq "referrer-policy"; then
        test_pass "Referrer-Policy présent"
    else
        test_fail "Referrer-Policy manquant"
    fi
    
    # Test 37 : Strict-Transport-Security
    test_start "Strict-Transport-Security (HSTS)"
    if curl -sI "$url" 2>/dev/null | grep -iq "strict-transport-security"; then
        test_pass "HSTS présent (inactif en HTTP, actif avec HTTPS)"
    else
        test_fail "HSTS manquant"
    fi
    
    # Test 38 : Permissions-Policy
    test_start "Permissions-Policy restrictif"
    if curl -sI "$url" 2>/dev/null | grep -iq "permissions-policy"; then
        test_pass "Permissions-Policy présent"
    else
        test_fail "Permissions-Policy manquant"
    fi
    
    # Test 39 : Server tokens masqués
    test_start "Server tokens masqués (pas de version nginx)"
    local server_header=$(curl -sI "$url" 2>/dev/null | grep -i "^server:" || echo "")
    if echo "$server_header" | grep -qv "[0-9]\+\.[0-9]"; then
        test_pass "Version Nginx masquée : $server_header"
    else
        test_fail "Version Nginx exposée : $server_header"
    fi
}

################################################################################
# TESTS - SECRETS (3 mesures)
################################################################################

test_secrets() {
    section "7. TESTS GESTION DES SECRETS (3 mesures)"
    
    # Test 40 : Secret JWT pas dans les variables d'environnement
    test_start "Secret JWT absent des env vars"
    if ! docker exec $SECURE_BACKEND_CONTAINER env 2>/dev/null | grep -q "JWT_SECRET="; then
        test_pass "JWT_SECRET absent des variables d'environnement"
    else
        test_fail "JWT_SECRET trouvé dans les variables d'environnement"
    fi
    
    # Test 41 : Secret monté via Docker secrets
    test_start "Secret monté dans /run/secrets"
    if docker exec $SECURE_BACKEND_CONTAINER test -f /run/secrets/jwt_secret 2>/dev/null; then
        test_pass "Secret accessible dans /run/secrets/jwt_secret"
    else
        test_fail "Secret non trouvé dans /run/secrets"
    fi
    
    # Test 42 : Scan Trivy secrets dans l'image
    test_start "Scan Trivy secrets : 0 secret détecté"
    local secrets_found=$(trivy image --scanners secret --format json demo-secure-frontend:1.0 2>/dev/null | jq '[.Results[]?.Secrets[]?] | length' 2>/dev/null || echo "unknown")
    if [[ "$secrets_found" == "0" ]]; then
        test_pass "0 secret détecté dans l'image frontend"
    else
        test_fail "$secrets_found secret(s) détecté(s)"
    fi
}

################################################################################
# TESTS - LOGS (2 mesures)
################################################################################

test_logs() {
    section "8. TESTS LOGS & ERREURS (2 mesures)"
    
    # Test 43 : Logs JSON structurés
    test_start "Logs JSON structurés (pino)"
    local log_sample=$(docker logs $SECURE_BACKEND_CONTAINER 2>&1 | tail -1)
    if echo "$log_sample" | jq -e '.level' > /dev/null 2>&1; then
        test_pass "Logs JSON structurés"
    else
        test_fail "Logs non structurés"
    fi
    
    # Test 44 : Données sensibles masquées dans les logs
    test_start "Données sensibles masquées (redact)"
    # Faire une requête avec mot de passe
    curl -s -X POST "http://localhost:$SECURE_FRONTEND_PORT/api/login" \
        -H "Content-Type: application/json" \
        -d '{"username":"test","password":"SuperSecret123456"}' > /dev/null 2>&1
    
    sleep 2
    
    if docker logs $SECURE_BACKEND_CONTAINER 2>&1 | tail -20 | grep -q "SuperSecret123456"; then
        test_fail "Mot de passe visible dans les logs"
    else
        test_pass "Mot de passe masqué dans les logs"
    fi
}

################################################################################
# RÉSUMÉ FINAL
################################################################################

print_summary() {
    section "RÉSUMÉ DES TESTS"
    
    local pass_rate=0
    if [[ $TESTS_TOTAL -gt 0 ]]; then
        pass_rate=$(awk "BEGIN {printf \"%.1f\", ($TESTS_PASSED / $TESTS_TOTAL) * 100}")
    fi
    
    echo ""
    echo -e "Total de tests exécutés : ${BLUE}$TESTS_TOTAL${NC}"
    echo -e "Tests réussis           : ${GREEN}$TESTS_PASSED${NC}"
    echo -e "Tests échoués           : ${RED}$TESTS_FAILED${NC}"
    echo -e "Taux de réussite        : ${BLUE}${pass_rate}%${NC}"
    echo ""
    
    if [[ $TESTS_FAILED -eq 0 ]]; then
        echo -e "${GREEN}✓✓✓ TOUS LES TESTS SONT PASSÉS ✓✓✓${NC}"
        echo -e "${GREEN}La version sécurisée respecte les 43 mesures de sécurité !${NC}"
        return 0
    else
        echo -e "${YELLOW}⚠ $TESTS_FAILED test(s) ont échoué${NC}"
        echo -e "${YELLOW}Vérifiez les logs ci-dessus pour les détails${NC}"
        return 1
    fi
}

################################################################################
# MAIN
################################################################################

main() {
    echo -e "${BLUE}"
    cat <<'EOF'
╔════════════════════════════════════════════════════════════════╗
║                                                                ║
║           TESTS DE SÉCURITÉ - 43 MESURES                      ║
║                                                                ║
║           Version Sécurisée (demo-secure-*)                   ║
║                                                                ║
╚════════════════════════════════════════════════════════════════╝
EOF
    echo -e "${NC}\n"
    
    # Vérification que les conteneurs sont actifs
    if ! docker ps | grep -q "$SECURE_BACKEND_CONTAINER"; then
        echo -e "${RED}[ERREUR]${NC} Conteneur $SECURE_BACKEND_CONTAINER non actif"
        echo "Lancez d'abord : cd app/secure && docker compose up -d"
        exit 1
    fi
    
    # Exécution des tests
    test_containers
    test_network
    test_images
    test_authentication
    test_api_protection
    test_http_headers
    test_secrets
    test_logs
    
    # Résumé
    print_summary
}

main "$@"
