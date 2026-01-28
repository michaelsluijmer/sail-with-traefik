#!/bin/bash

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PORTS_FILE="$SCRIPT_DIR/ports.yml"
CERTS_DIR="$SCRIPT_DIR/certs"

if [[ ! -f "$PORTS_FILE" ]]; then
    echo "projects:" > "$PORTS_FILE"
fi

get_all_domains() {
    grep -E "^      - " "$PORTS_FILE" | sed 's/^      - //'
}

regenerate_certs() {
    local domains=()
    while IFS= read -r domain; do
        [[ -n "$domain" ]] && domains+=("$domain")
    done < <(get_all_domains)

    domains+=("traefik.test")
    
    if [[ ${#domains[@]} -eq 0 ]]; then
        echo "No domains registered, skipping certificate generation"
        return
    fi
    
    echo "Regenerating certificate for: ${domains[*]}"
    mkcert -cert-file "$CERTS_DIR/wildcard.pem" -key-file "$CERTS_DIR/wildcard-key.pem" "${domains[@]}" 2>/dev/null
    
    if docker ps --format '{{.Names}}' | grep -q "^traefik$"; then
        docker restart traefik >/dev/null 2>&1
        echo "Traefik restarted"
    fi
}

get_next_ports() {
    local max_db=3305
    local max_redis=6378
    
    while IFS= read -r line; do
        if [[ $line =~ db:\ ([0-9]+) ]]; then
            port="${BASH_REMATCH[1]}"
            ((port > max_db)) && max_db=$port
        fi
        if [[ $line =~ redis:\ ([0-9]+) ]]; then
            port="${BASH_REMATCH[1]}"
            ((port > max_redis)) && max_redis=$port
        fi
    done < "$PORTS_FILE"
    
    echo "$((max_db + 1)) $((max_redis + 1))"
}

project_exists() {
    grep -q "^  $1:$" "$PORTS_FILE" 2>/dev/null
}

cmd_add() {
    local project="$1"
    shift
    local domains=("$@")
    
    if [[ -z "$project" ]]; then
        echo "Usage: ports.sh add <projectname> [domain1] [domain2] ..."
        echo "Example: ports.sh add myapp myapp.test api.myapp.test mail.myapp.test"
        exit 1
    fi
    
    if project_exists "$project"; then
        echo "Project '$project' already exists:"
        cmd_show "$project"
        exit 1
    fi
    
    if [[ ${#domains[@]} -eq 0 ]]; then
        domains=("$project.test")
    fi
    
    read -r next_db next_redis <<< "$(get_next_ports)"
    
    {
        echo "  $project:"
        echo "    db: $next_db"
        echo "    redis: $next_redis"
        echo "    domains:"
        for domain in "${domains[@]}"; do
            echo "      - $domain"
        done
    } >> "$PORTS_FILE"
    
    echo "Added '$project':"
    echo ""
    echo "Ports (add to .env):"
    echo "  FORWARD_DB_PORT=$next_db"
    echo "  FORWARD_REDIS_PORT=$next_redis"
    echo ""
    echo "Domains:"
    for domain in "${domains[@]}"; do
        echo "  - $domain"
    done
    echo ""
    regenerate_certs
}

cmd_remove() {
    local project="$1"
    
    if [[ -z "$project" ]]; then
        echo "Usage: ports.sh remove <projectname>"
        exit 1
    fi
    
    if ! project_exists "$project"; then
        echo "Project '$project' not found"
        exit 1
    fi
    
    local tmp_file=$(mktemp)
    awk -v proj="  $project:" '
        $0 == proj { skip=1; next }
        /^  [a-zA-Z0-9_-]+:$/ { skip=0 }
        !skip { print }
    ' "$PORTS_FILE" > "$tmp_file"
    mv "$tmp_file" "$PORTS_FILE"
    
    echo "Removed '$project'"
    echo ""
    regenerate_certs
}

cmd_domain() {
    local action="$1"
    local project="$2"
    local domain="$3"
    
    if [[ -z "$action" || -z "$project" || -z "$domain" ]]; then
        echo "Usage: ports.sh domain <add|remove> <projectname> <domain>"
        exit 1
    fi
    
    if ! project_exists "$project"; then
        echo "Project '$project' not found"
        exit 1
    fi
    
    case "$action" in
        add)
            local tmp_file=$(mktemp)
            awk -v proj="  $project:" -v domain="      - $domain" '
                { print }
                $0 == proj { in_proj=1 }
                in_proj && /^    domains:$/ { 
                    getline; print
                    print domain
                    in_proj=0
                }
            ' "$PORTS_FILE" > "$tmp_file"
            mv "$tmp_file" "$PORTS_FILE"
            echo "Added domain '$domain' to '$project'"
            ;;
        remove)
            sed -i '' "/^      - $domain$/d" "$PORTS_FILE"
            echo "Removed domain '$domain' from '$project'"
            ;;
        *)
            echo "Unknown action: $action (use 'add' or 'remove')"
            exit 1
            ;;
    esac
    
    echo ""
    regenerate_certs
}

cmd_show() {
    local project="$1"
    
    if [[ -z "$project" ]]; then
        echo "Usage: ports.sh show <projectname>"
        exit 1
    fi
    
    if ! project_exists "$project"; then
        echo "Project '$project' not found"
        exit 1
    fi
    
    awk -v proj="  $project:" '
        $0 == proj { in_proj=1 }
        in_proj && /^  [a-zA-Z0-9_-]+:$/ && $0 != proj { exit }
        in_proj && /db:/ { print "FORWARD_DB_PORT=" $2 }
        in_proj && /redis:/ { print "FORWARD_REDIS_PORT=" $2 }
        in_proj && /^      - / { gsub(/^      - /, ""); print "Domain: " $0 }
    ' "$PORTS_FILE"
}

cmd_list() {
    echo "Project          DB      Redis   Domains"
    echo "──────────────────────────────────────────────────────"
    
    awk '
        /^  [a-zA-Z0-9_-]+:$/ {
            if (project != "") {
                printf "%-16s %-7s %-7s %s\n", project, db, redis, domains
            }
            project = $0
            gsub(/^  /, "", project)
            gsub(/:$/, "", project)
            db = ""
            redis = ""
            domains = ""
        }
        /db:/ { db = $2 }
        /redis:/ { redis = $2 }
        /^      - / { 
            d = $0
            gsub(/^      - /, "", d)
            if (domains == "") domains = d
            else domains = domains ", " d
        }
        END {
            if (project != "") {
                printf "%-16s %-7s %-7s %s\n", project, db, redis, domains
            }
        }
    ' "$PORTS_FILE"
}

cmd_certs() {
    regenerate_certs
}

cmd_help() {
    echo "Usage: ports.sh <command> [arguments]"
    echo ""
    echo "Commands:"
    echo "  add <project> [domains...]   Add project with ports and optional domains"
    echo "                               Default domains: <project>.test, mail.<project>.test"
    echo "  remove <project>             Remove project from registry"
    echo "  domain add <project> <domain>    Add domain to existing project"
    echo "  domain remove <project> <domain> Remove domain from project"
    echo "  show <project>               Show .env lines and domains for a project"
    echo "  list                         List all projects, ports and domains"
    echo "  certs                        Regenerate TLS certificates"
    echo "  help                         Show this help"
    echo ""
    echo "Examples:"
    echo "  ports.sh add myapp                          # Uses default domains"
    echo "  ports.sh add myapp myapp.test api.myapp.test"
    echo "  ports.sh domain add myapp admin.myapp.test"
}

case "${1:-help}" in
    add)    shift; cmd_add "$@" ;;
    remove) cmd_remove "$2" ;;
    domain) cmd_domain "$2" "$3" "$4" ;;
    show)   cmd_show "$2" ;;
    list)   cmd_list ;;
    certs)  cmd_certs ;;
    help)   cmd_help ;;
    *)      cmd_help; exit 1 ;;
esac
