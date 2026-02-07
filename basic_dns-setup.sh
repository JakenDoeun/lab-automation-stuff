#!/bin/bash

# ------------------------------------------------------------------
# DNS Master/Slave Automation Tool
# BIND DNS Deployment Script
#
# Author  : Vandoeun 
# Created : 2026, Feb
# Purpose : Lab automation for BIND DNS master/slave setup
# Notes   : Assisted by AI tools for learning and development purposes ONLY
# Warning : Use in production environments is NOT recommended without thorough review and testing
# ------------------------------------------------------------------


# strict error handling
set -euo pipefail

#===========================
# USABLE DISPLAY FUNCTIONS==
#===========================

# print info message
print_info() {
    echo "[INFO] ${1}" >&2
}

# print success message
print_ok() {
    echo "[OK]   ${1}" >&2
}

# print warning message
print_warn() {
    echo "[WARN] ${1}" >&2
}

# print error message
print_fail() {
    echo "[FAIL] ${1}" >&2
}

# print section header
print_section() {
    echo "" >&2
    echo "════════════════════════════════════════════════════════════════════════════════" >&2
    echo "  ${1}" >&2
    echo "════════════════════════════════════════════════════════════════════════════════" >&2
}

# print subsection header
print_subsection() {
    echo "" >&2
    echo "────────────────────────────────────────────────────────────────" >&2
    echo "  ${1}" >&2
    echo "────────────────────────────────────────────────────────────────" >&2
}

# print banner
print_banner() {
    echo "" >&2
    echo "════════════════════════════════════════════════════════════════════════════════" >&2
    echo "                      DNS MASTER/SLAVE AUTOMATION TOOL" >&2
    echo "                      BIND DNS Deployment script" >&2
    echo "════════════════════════════════════════════════════════════════════════════════" >&2
    echo "" >&2
}
#================================================================================================

# check if script is running with root privileges
check_root_privileges() {
    if [[ "${EUID}" -ne 0 ]]; then
        print_fail "This script must be run as root"
        echo "         Please run with sudo or as root user" >&2
        exit 1
    fi
    print_ok "Running with root privileges"
}


# detect linux distribution family
detect_os_family() {
    local os_family=""
    
    if [[ -f /etc/debian_version ]]; then
        os_family="debian"
    elif [[ -f /etc/redhat-release ]]; then
        os_family="rhel"
    else
        print_fail "Unsupported Linux distribution"
        echo "         This script supports Debian/Ubuntu and RHEL/CentOS/Rocky/Alma only" >&2
        exit 1
    fi
    
    echo "${os_family}"
}

# set dns service variables based on detected os
configure_os_variables() {
    local os_family
    os_family=$(detect_os_family)
    
    case "${os_family}" in
        debian)
            SERVICE_NAME="bind9"
            ZONE_DIR="/etc/bind/zones"
            NAMED_CONF_LOCAL="/etc/bind/named.conf.local"
            NAMED_CONF_OPTIONS="/etc/bind/named.conf.options"
            ;;
        
        rhel)
            SERVICE_NAME="named"
            ZONE_DIR="/var/named"
            NAMED_CONF="/etc/named.conf"
            ;;
        
        *)
            print_fail "Unknown OS family: ${os_family}"
            exit 1
            ;;
    esac
    
    export SERVICE_NAME
    export ZONE_DIR
    export NAMED_CONF_LOCAL
    export NAMED_CONF_OPTIONS
    export NAMED_CONF
    export OS_FAMILY="${os_family}"
}

# display detected environment configuration
print_environment_summary() {
    print_subsection "Environment Detection"
    
    echo "  Operating System : ${OS_FAMILY^}" >&2
    echo "  DNS Service      : ${SERVICE_NAME}" >&2
    echo "  Zone Directory   : ${ZONE_DIR}" >&2
    
    if [[ "${OS_FAMILY}" == "debian" ]]; then
        echo "  Config (Local)   : ${NAMED_CONF_LOCAL}" >&2
        echo "  Config (Options) : ${NAMED_CONF_OPTIONS}" >&2
    else
        echo "  Config File      : ${NAMED_CONF}" >&2
    fi
    
    print_ok "Environment detected successfully"
}

# detect all non-loopback ipv4 addresses on local machine
detect_local_ips() {
    ip -4 addr show | grep -oP '(?<=inet\s)\d+(\.\d+){3}' | grep -v '^127\.' || true
}

# display and allow user to select local ip
select_local_ip() {
    local -a ip_list
    local selection
    local ip_count
    
    print_subsection "Local IP Address Selection"
    
    mapfile -t ip_list < <(detect_local_ips)
    ip_count=${#ip_list[@]}
    
    if [[ ${ip_count} -eq 0 ]]; then
        print_fail "No non-loopback IPv4 addresses found"
        echo "         Please configure network interface first" >&2
        exit 1
    fi
    
    echo "" >&2
    echo "  Available local IP addresses:" >&2
    echo "" >&2
    for i in "${!ip_list[@]}"; do
        printf "    %d) %s\n" "$((i+1))" "${ip_list[$i]}" >&2
    done
    echo "" >&2
    
    if [[ ${ip_count} -eq 1 ]]; then
        print_ok "Automatically selected: ${ip_list[0]}"
        echo "${ip_list[0]}"
        return 0
    fi
    
    while true; do
        read -p "  Select the IP to use for this DNS server [1-${ip_count}]: " selection
        
        if ! [[ "${selection}" =~ ^[0-9]+$ ]]; then
            print_warn "Please enter a number between 1 and ${ip_count}"
            continue
        fi
        
        if [[ ${selection} -ge 1 && ${selection} -le ${ip_count} ]]; then
            local selected_ip="${ip_list[$((selection-1))]}"
            print_ok "Selected: ${selected_ip}"
            echo "${selected_ip}"
            return 0
        else
            print_warn "Please enter a number between 1 and ${ip_count}"
        fi
    done
}

# validate ipv4 address format and range
validate_ipv4_format() {
    local ip="${1}"
    
    if ! [[ "${ip}" =~ ^[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}$ ]]; then
        print_fail "Invalid IPv4 format: ${ip}"
        echo "         Expected format: x.x.x.x (dotted decimal notation)" >&2
        return 1
    fi
    
    local IFS='.'
    local -a octets=(${ip})
    
    for octet in "${octets[@]}"; do
        octet=$((10#${octet}))
        
        if [[ "${octet}" -lt 0 || "${octet}" -gt 255 ]]; then
            print_fail "Invalid IPv4 address: ${ip}"
            echo "         Each octet must be between 0 and 255" >&2
            return 1
        fi
    done
    
    return 0
}

# check if bind is already installed
check_bind_installed() {
    if command -v named >/dev/null 2>&1; then
        return 0
    fi
    
    if command -v named-checkconf >/dev/null 2>&1; then
        return 0
    fi
    
    return 1
}

# install bind packages for debian-based systems
install_bind_debian() {
    print_info "Updating package cache..."
    apt-get update -qq
    
    print_info "Installing BIND9 packages..."
    DEBIAN_FRONTEND=noninteractive apt-get install -y \
        bind9 \
        bind9utils \
        dnsutils >/dev/null 2>&1
    
    return $?
}

# install bind packages for rhel-based systems
install_bind_rhel() {
    local pkg_manager
    
    if command -v dnf >/dev/null 2>&1; then
        pkg_manager="dnf"
    elif command -v yum >/dev/null 2>&1; then
        pkg_manager="yum"
    else
        print_fail "No package manager found (dnf/yum)"
        return 1
    fi
    
    print_info "Installing BIND packages..."
    ${pkg_manager} install -y bind bind-utils >/dev/null 2>&1
    
    return $?
}

# install bind packages with idempotency
install_bind_packages() {
    print_subsection "BIND Installation"
    
    if check_bind_installed; then
        print_ok "BIND is already installed"
        return 0
    fi
    
    print_info "BIND not found - installing required packages"
    
    if [[ "${OS_FAMILY}" == "debian" ]]; then
        if ! install_bind_debian; then
            print_fail "BIND installation failed"
            return 1
        fi
    elif [[ "${OS_FAMILY}" == "rhel" ]]; then
        if ! install_bind_rhel; then
            print_fail "BIND installation failed"
            return 1
        fi
    fi
    
    print_ok "BIND installed successfully"
    return 0
}

# create backup of configuration file before modification
backup_config_file() {
    local config_file="${1}"
    local backup_file="${config_file}.backup.$(date +%Y%m%d_%H%M%S)"
    
    if [[ -f "${config_file}" ]]; then
        cp "${config_file}" "${backup_file}"
    fi
}

# configure bind listening for debian-based systems
configure_bind_listening_debian() {
    local config_file="${NAMED_CONF_OPTIONS}"
    
    if [[ ! -f "${config_file}" ]]; then
        print_fail "Configuration file not found: ${config_file}"
        return 1
    fi
    
    backup_config_file "${config_file}"
    
    if grep -q "listen-on port 53 { any; };" "${config_file}" && \
       grep -q "listen-on-v6 { any; };" "${config_file}" && \
       grep -q "allow-query { any; };" "${config_file}"; then
        print_ok "LAN listening already configured"
        return 0
    fi
    
    cat > "${config_file}" <<'EOF'
options {
    directory "/var/cache/bind";
    
    // listen on all interfaces
    listen-on port 53 { any; };
    listen-on-v6 { any; };
    
    // allow queries from any client
    allow-query { any; };
    
    // enable recursion for lab environment
    recursion yes;
    
    // dnssec validation
    dnssec-validation auto;
    
    // forwarders can be added here if needed
};
EOF
    
    print_ok "LAN listening configured"
    return 0
}

# configure bind listening for rhel-based systems
configure_bind_listening_rhel() {
    local config_file="${NAMED_CONF}"
    
    if [[ ! -f "${config_file}" ]]; then
        print_fail "Configuration file not found: ${config_file}"
        return 1
    fi
    
    backup_config_file "${config_file}"
    
    if grep -q "listen-on port 53 { any; };" "${config_file}" && \
       grep -q "listen-on-v6 { any; };" "${config_file}" && \
       grep -q "allow-query { any; };" "${config_file}"; then
        print_ok "LAN listening already configured"
        return 0
    fi
    
    sed -i 's/listen-on port 53 { 127\.0\.0\.1; };/listen-on port 53 { any; };/' "${config_file}"
    sed -i 's/listen-on-v6 port 53 { ::1; };/listen-on-v6 { any; };/' "${config_file}"
    sed -i 's/allow-query[[:space:]]*{[[:space:]]*localhost;[[:space:]]*};/allow-query { any; };/' "${config_file}"
    
    if ! grep -q "allow-query" "${config_file}"; then
        sed -i '/^options {/a\    allow-query { any; };' "${config_file}"
    fi
    
    if ! grep -q "recursion yes;" "${config_file}"; then
        sed -i '/^options {/a\    recursion yes;' "${config_file}"
    fi
    
    print_ok "LAN listening configured"
    return 0
}

# validate bind configuration syntax
validate_bind_config() {
    if named-checkconf 2>/dev/null; then
        return 0
    else
        print_fail "Configuration syntax validation failed"
        echo "         Run 'named-checkconf' for details" >&2
        return 1
    fi
}

# configure bind listening with validation
configure_bind_listening() {
    print_subsection "BIND Listening Configuration"
    
    if [[ "${OS_FAMILY}" == "debian" ]]; then
        if ! configure_bind_listening_debian; then
            return 1
        fi
    elif [[ "${OS_FAMILY}" == "rhel" ]]; then
        if ! configure_bind_listening_rhel; then
            return 1
        fi
    fi
    
    print_info "Validating configuration syntax..."
    if ! validate_bind_config; then
        return 1
    fi
    
    print_ok "Configuration validated successfully"
    return 0
}

#──────────────────────────────────────────────────────────────────────────────
# FORWARD & REVERSE ZONE GENERATION
#──────────────────────────────────────────────────────────────────────────────

# generate or increment dns serial number with proper bounds checking
generate_zone_serial() {
    local zone_file="${1:-}"
    local current_date
    local current_serial
    local serial_date
    local serial_counter
    local new_serial
    
    current_date=$(date +%Y%m%d)
    
    # if zone file doesn't exist or no argument provided, create initial serial
    if [[ -z "${zone_file}" ]] || [[ ! -f "${zone_file}" ]]; then
        new_serial="${current_date}01"
        echo "${new_serial}"
        return 0
    fi
    
    # extract current serial from existing zone file
    current_serial=$(grep -A 5 'SOA' "${zone_file}" | grep -oP '^\s*\K\d{10}(?=\s*;.*Serial)' | head -n 1)
    
    # if no valid serial found in existing file, create initial serial
    if [[ -z "${current_serial}" ]] || ! [[ "${current_serial}" =~ ^[0-9]{10}$ ]]; then
        new_serial="${current_date}01"
        echo "${new_serial}"
        return 0
    fi
    
    # extract date and counter from current serial
    serial_date="${current_serial:0:8}"
    serial_counter="${current_serial:8:2}"
    
    # remove leading zeros from counter for arithmetic
    serial_counter=$((10#${serial_counter}))
    
    # determine new serial based on date comparison
    if [[ "${serial_date}" -lt "${current_date}" ]]; then
        # old date - reset to today with counter 01
        new_serial="${current_date}01"
    elif [[ "${serial_date}" -eq "${current_date}" ]]; then
        # same date - increment counter
        serial_counter=$((serial_counter + 1))
        
        # check if counter would exceed 99
        if [[ ${serial_counter} -gt 99 ]]; then
            print_fail "Serial counter exceeded maximum (99) for date ${current_date}"
            echo "         Cannot create more than 99 zone versions per day" >&2
            return 1
        fi
        
        # format counter with leading zero if needed
        new_serial=$(printf "%s%02d" "${current_date}" "${serial_counter}")
    else
        # serial date is in the future - this should never happen
        print_fail "Existing serial date (${serial_date}) is in the future"
        echo "         Current date: ${current_date}" >&2
        return 1
    fi
    
    # validate new serial is within 32-bit unsigned integer range
    if [[ ${new_serial} -gt 4294967295 ]]; then
        print_fail "Generated serial ${new_serial} exceeds maximum value 4294967295"
        return 1
    fi
    
    # validate new serial is greater than current serial
    if [[ ${new_serial} -le ${current_serial} ]]; then
        print_fail "New serial ${new_serial} is not greater than current serial ${current_serial}"
        return 1
    fi
    
    echo "${new_serial}"
    return 0
}

# calculate reverse zone name from ipv4 address
calculate_reverse_zone() {
    local ip="${1}"
    local IFS='.'
    local -a octets=(${ip})
    
    echo "${octets[2]}.${octets[1]}.${octets[0]}.in-addr.arpa"
}

# extract last octet from ipv4 address
get_last_octet() {
    local ip="${1}"
    echo "${ip##*.}"
}

# check if zone file exists
check_zone_file_exists() {
    local zone_file="${1}"
    
    if [[ -f "${zone_file}" ]]; then
        return 0
    fi
    
    return 1
}

# handle existing zone file
handle_existing_zone_file() {
    local zone_file="${1}"
    local zone_type="${2}"
    local action
    
    print_warn "Existing ${zone_type} zone file found: ${zone_file}"
    
    echo "" >&2
    echo "  Options:" >&2
    echo "    1) Overwrite with new zone file" >&2
    echo "    2) Keep existing zone file" >&2
    echo "    3) Abort operation" >&2
    echo "" >&2
    
    
    while true; do
        read -p "  Select option [1-3]: " action
        
        case "${action}" in
            1)
                print_info "Overwriting existing ${zone_type} zone file"
                return 0
                ;;
            2)
                print_ok "Keeping existing ${zone_type} zone file"
                return 1
                ;;
            3)
                print_info "Operation aborted by user"
                exit 0
                ;;
            *)
                print_warn "Please enter 1, 2, or 3"
                ;;
        esac
    done
}

# validate required parameters before zone creation
validate_zone_parameters() {
    local domain="${1}"
    local server_ip="${2}"
    
    if [[ -z "${domain}" ]]; then
        print_fail "Domain name is empty - cannot create zone"
        return 1
    fi
    
    if [[ -z "${server_ip}" ]]; then
        print_fail "Server IP is empty - cannot create zone"
        return 1
    fi
    
    if ! validate_ipv4_format "${server_ip}"; then
        print_fail "Server IP is invalid - cannot create zone"
        return 1
    fi
    
    return 0
}

# create forward dns zone file
create_forward_zone() {
    local domain="${1}"
    local server_ip="${2}"
    local zone_dir="${3}"
    local zone_file="${zone_dir}/db.${domain}"
    local serial
    local should_create=true
    
    if ! validate_zone_parameters "${domain}" "${server_ip}"; then
        print_fail "Forward zone creation failed: invalid parameters"
        exit 1
    fi
    
    mkdir -p "${zone_dir}"
    
    if check_zone_file_exists "${zone_file}"; then
        if ! handle_existing_zone_file "${zone_file}" "forward"; then
            should_create=false
        fi
    fi
    
    if [[ "${should_create}" == true ]]; then
        # generate serial with auto-increment if zone exists
        if ! serial=$(generate_zone_serial "${zone_file}"); then
            print_fail "Failed to generate valid serial number"
            exit 1
        fi
        
        cat > "${zone_file}" <<EOF
\$TTL 86400
@   IN  SOA ns1.${domain}. admin.${domain}. (
        ${serial}   ; Serial
        3600        ; Refresh
        1800        ; Retry
        604800      ; Expire
        86400 )     ; Minimum TTL

; name server records
@   IN  NS  ns1.${domain}.

; address records
@   IN  A   ${server_ip}
ns1 IN  A   ${server_ip}
EOF
    fi
    
    echo "${zone_file}"
}

# create reverse dns zone file
create_reverse_zone() {
    local domain="${1}"
    local server_ip="${2}"
    local zone_dir="${3}"
    local reverse_zone
    local last_octet
    local zone_file
    local serial
    local should_create=true
    
    if ! validate_zone_parameters "${domain}" "${server_ip}"; then
        print_fail "Reverse zone creation failed: invalid parameters"
        exit 1
    fi
    
    reverse_zone=$(calculate_reverse_zone "${server_ip}")
    last_octet=$(get_last_octet "${server_ip}")
    zone_file="${zone_dir}/db.${reverse_zone}"
    
    mkdir -p "${zone_dir}"
    
    if check_zone_file_exists "${zone_file}"; then
        if ! handle_existing_zone_file "${zone_file}" "reverse"; then
            should_create=false
        fi
    fi
    
    if [[ "${should_create}" == true ]]; then
        # generate serial with auto-increment if zone exists
        if ! serial=$(generate_zone_serial "${zone_file}"); then
            print_fail "Failed to generate valid serial number"
            exit 1
        fi
        
        cat > "${zone_file}" <<EOF
\$TTL 86400
@   IN  SOA ns1.${domain}. admin.${domain}. (
        ${serial}   ; Serial
        3600        ; Refresh
        1800        ; Retry
        604800      ; Expire
        86400 )     ; Minimum TTL

; name server records
@   IN  NS  ns1.${domain}.

; ptr records
${last_octet}   IN  PTR ns1.${domain}.
EOF
    fi
    
    echo "${zone_file}"
}

# set correct ownership and permissions for zone files
set_zone_file_permissions() {
    local zone_file="${1}"
    local os_family="${2}"
    
    if [[ ! -f "${zone_file}" ]]; then
        print_warn "Zone file not found: ${zone_file}"
        return 1
    fi
    
    if [[ "${os_family}" == "debian" ]]; then
        chown bind:bind "${zone_file}" 2>/dev/null || true
        chmod 644 "${zone_file}"
    elif [[ "${os_family}" == "rhel" ]]; then
        chown named:named "${zone_file}" 2>/dev/null || true
        chmod 640 "${zone_file}"
        
        if command -v restorecon >/dev/null 2>&1; then
            restorecon -v "${zone_file}" 2>/dev/null || true
        fi
    fi
}

# validate forward zone file syntax
validate_forward_zone() {
    local domain="${1}"
    local zone_file="${2}"
    
    if [[ ! -f "${zone_file}" ]]; then
        print_fail "Forward zone file not found: ${zone_file}"
        return 1
    fi
    
    if named-checkzone "${domain}" "${zone_file}" >/dev/null 2>&1; then
        return 0
    else
        print_fail "Forward zone validation failed: ${zone_file}"
        echo "         Run: named-checkzone ${domain} ${zone_file}" >&2
        named-checkzone "${domain}" "${zone_file}" >&2
        return 1
    fi
}

# validate reverse zone file syntax
validate_reverse_zone() {
    local server_ip="${1}"
    local zone_file="${2}"
    local reverse_zone
    
    reverse_zone=$(calculate_reverse_zone "${server_ip}")
    
    if [[ ! -f "${zone_file}" ]]; then
        print_fail "Reverse zone file not found: ${zone_file}"
        return 1
    fi
    
    if named-checkzone "${reverse_zone}" "${zone_file}" >/dev/null 2>&1; then
        return 0
    else
        print_fail "Reverse zone validation failed: ${zone_file}"
        echo "         Run: named-checkzone ${reverse_zone} ${zone_file}" >&2
        named-checkzone "${reverse_zone}" "${zone_file}" >&2
        return 1
    fi
}

# create and validate forward and reverse zones
generate_dns_zones() {
    local domain="${1}"
    local server_ip="${2}"
    local zone_dir="${3}"
    local os_family="${4}"
    local forward_zone_file
    local reverse_zone_file
    
    print_subsection "DNS Zone File Generation"
    
    if ! validate_zone_parameters "${domain}" "${server_ip}"; then
        print_fail "Cannot generate zones: invalid parameters"
        return 1
    fi
    
    print_info "Processing forward zone for ${domain}..."
    forward_zone_file=$(create_forward_zone "${domain}" "${server_ip}" "${zone_dir}")
    set_zone_file_permissions "${forward_zone_file}" "${os_family}"
    print_ok "Forward zone ready: ${forward_zone_file}"
    
    print_info "Processing reverse zone..."
    reverse_zone_file=$(create_reverse_zone "${domain}" "${server_ip}" "${zone_dir}")
    set_zone_file_permissions "${reverse_zone_file}" "${os_family}"
    print_ok "Reverse zone ready: ${reverse_zone_file}"
    
    print_info "Validating zone files..."
    
    if ! validate_forward_zone "${domain}" "${forward_zone_file}"; then
        print_fail "Forward zone validation failed - aborting"
        return 1
    fi
    
    if ! validate_reverse_zone "${server_ip}" "${reverse_zone_file}"; then
        print_fail "Reverse zone validation failed - aborting"
        return 1
    fi
    
    print_ok "All zones validated successfully"
    return 0
}


# check if zone already exists in configuration
check_zone_exists() {
    local config_file="${1}"
    local zone_name="${2}"
    
    if [[ ! -f "${config_file}" ]]; then
        return 1
    fi
    
    if grep -q "^zone \"${zone_name}\"" "${config_file}" 2>/dev/null; then
        return 0
    fi
    
    return 1
}

# safe remove existing zone declaration
remove_zone_declaration() {
    local config_file="${1}"
    local zone_name="${2}"
    local temp_file="${config_file}.zoneremove.tmp"
    
    sed "/^zone \"${zone_name}\"/,/^};/d" "${config_file}" > "${temp_file}"
    mv "${temp_file}" "${config_file}"
}

# handle existing zone configuration
handle_existing_zone_config() {
    local config_file="${1}"
    local domain="${2}"
    local reverse_zone="${3}"
    local forward_exists=false
    local reverse_exists=false
    local action
    
    if check_zone_exists "${config_file}" "${domain}"; then
        forward_exists=true
    fi
    
    if check_zone_exists "${config_file}" "${reverse_zone}"; then
        reverse_exists=true
    fi
    
    if [[ "${forward_exists}" == false && "${reverse_exists}" == false ]]; then
        return 0
    fi
    
    print_warn "Existing zone configuration found in named.conf"
    
    if [[ "${forward_exists}" == true ]]; then
        echo "         Forward zone: ${domain}" >&2
    fi
    
    if [[ "${reverse_exists}" == true ]]; then
        echo "         Reverse zone: ${reverse_zone}" >&2
    fi
    
    echo "" >&2
    echo "  Options:" >&2
    echo "    1) Remove and recreate zone configuration" >&2
    echo "    2) Keep existing zone configuration" >&2
    echo "    3) Abort operation" >&2
    echo "" >&2
    
    while true; do
        read -p "  Select option [1-3]: " action
        
        case "${action}" in
            1)
                print_info "Removing existing zone declarations..."
                if [[ "${forward_exists}" == true ]]; then
                    remove_zone_declaration "${config_file}" "${domain}"
                fi
                if [[ "${reverse_exists}" == true ]]; then
                    remove_zone_declaration "${config_file}" "${reverse_zone}"
                fi
                return 0
                ;;
            2)
                print_ok "Keeping existing zone configuration"
                return 1
                ;;
            3)
                print_info "Operation aborted by user"
                exit 0
                ;;
            *)
                print_warn "Please enter 1, 2, or 3"
                ;;
        esac
    done
}


# configure master zones for debian-based systems
configure_master_debian() {
    local domain="${1}"
    local server_ip="${2}"
    local slave_ip="${3}"
    local zone_dir="${4}"
    local reverse_zone
    local should_add
    
    reverse_zone=$(calculate_reverse_zone "${server_ip}")
    
    if ! handle_existing_zone_config "${NAMED_CONF_LOCAL}" "${domain}" "${reverse_zone}"; then
        return 0
    fi
    
    cat >> "${NAMED_CONF_LOCAL}" <<EOF

// forward zone
zone "${domain}" {
    type master;
    file "${zone_dir}/db.${domain}";
    allow-transfer { ${slave_ip}; };
    notify yes;
};

// reverse zone
zone "${reverse_zone}" {
    type master;
    file "${zone_dir}/db.${reverse_zone}";
    allow-transfer { ${slave_ip}; };
    notify yes;
};
EOF
    
    print_ok "Master zones configured"
}

#configure master zones for rhel-based systems
configure_master_rhel() {
    local domain="${1}"
    local server_ip="${2}"
    local slave_ip="${3}"
    local zone_dir="${4}"
    local reverse_zone
    
    reverse_zone=$(calculate_reverse_zone "${server_ip}")
    
    if ! handle_existing_zone_config "${NAMED_CONF}" "${domain}" "${reverse_zone}"; then
        return 0
    fi
    
    cat >> "${NAMED_CONF}" <<EOF

// forward zone
zone "${domain}" {
    type master;
    file "${zone_dir}/db.${domain}";
    allow-transfer { ${slave_ip}; };
    notify yes;
};

// reverse zone
zone "${reverse_zone}" {
    type master;
    file "${zone_dir}/db.${reverse_zone}";
    allow-transfer { ${slave_ip}; };
    notify yes;
};
EOF
    
    print_ok "Master zones configured"
}

#prepare slave zone directory
prepare_slave_directory() {
    local zone_dir="${1}"
    local os_family="${2}"
    
    mkdir -p "${zone_dir}/slaves"
    
    if [[ "${os_family}" == "debian" ]]; then
        chown -R bind:bind "${zone_dir}/slaves" 2>/dev/null || true
        chmod 755 "${zone_dir}/slaves"
    elif [[ "${os_family}" == "rhel" ]]; then
        chown -R named:named "${zone_dir}/slaves" 2>/dev/null || true
        chmod 770 "${zone_dir}/slaves"
        
        if command -v restorecon >/dev/null 2>&1; then
            restorecon -Rv "${zone_dir}/slaves" 2>/dev/null || true
        fi
    fi
}

#configure slave zones for debian-based systems
configure_slave_debian() {
    local domain="${1}"
    local server_ip="${2}"
    local master_ip="${3}"
    local zone_dir="${4}"
    local reverse_zone
    
    reverse_zone=$(calculate_reverse_zone "${server_ip}")
    
    prepare_slave_directory "${zone_dir}" "debian"
    
    if ! handle_existing_zone_config "${NAMED_CONF_LOCAL}" "${domain}" "${reverse_zone}"; then
        return 0
    fi
    
    cat >> "${NAMED_CONF_LOCAL}" <<EOF

// forward zone
zone "${domain}" {
    type slave;
    file "${zone_dir}/slaves/db.${domain}";
    masters { ${master_ip}; };
};

// reverse zone
zone "${reverse_zone}" {
    type slave;
    file "${zone_dir}/slaves/db.${reverse_zone}";
    masters { ${master_ip}; };
};
EOF
    
    print_ok "Slave zones configured"
}

# configure slave zones for rhel-based systems
configure_slave_rhel() {
    local domain="${1}"
    local server_ip="${2}"
    local master_ip="${3}"
    local zone_dir="${4}"
    local reverse_zone
    
    reverse_zone=$(calculate_reverse_zone "${server_ip}")
    
    prepare_slave_directory "${zone_dir}" "rhel"
    
    if ! handle_existing_zone_config "${NAMED_CONF}" "${domain}" "${reverse_zone}"; then
        return 0
    fi
    
    cat >> "${NAMED_CONF}" <<EOF

// forward zone
zone "${domain}" {
    type slave;
    file "slaves/db.${domain}";
    masters { ${master_ip}; };
};

// reverse zone
zone "${reverse_zone}" {
    type slave;
    file "slaves/db.${reverse_zone}";
    masters { ${master_ip}; };
};
EOF
    
    print_ok "Slave zones configured"
}

# validate bind configuration syntax
validate_role_config() {
    if named-checkconf 2>/dev/null; then
        return 0
    else
        print_fail "Configuration syntax validation failed"
        echo "         Run 'named-checkconf' for details" >&2
        named-checkconf >&2
        return 1
    fi
}

# configure dns master or slave role (based role and linux family)
configure_dns_role() {
    local role="${1}"
    local domain="${2}"
    local server_ip="${3}"
    local peer_ip="${4}"
    local zone_dir="${5}"
    local os_family="${6}"
    
    print_subsection "DNS Role Configuration"
    
    if [[ "${role}" != "master" && "${role}" != "slave" ]]; then
        print_fail "Invalid role: ${role}"
        echo "         Must be 'master' or 'slave'" >&2
        return 1
    fi
    
    print_info "Configuring ${role} role..."
    
    if [[ "${role}" == "master" ]]; then
        if [[ "${os_family}" == "debian" ]]; then
            configure_master_debian "${domain}" "${server_ip}" "${peer_ip}" "${zone_dir}"
        elif [[ "${os_family}" == "rhel" ]]; then
            configure_master_rhel "${domain}" "${server_ip}" "${peer_ip}" "${zone_dir}"
        fi
    elif [[ "${role}" == "slave" ]]; then
        if [[ "${os_family}" == "debian" ]]; then
            configure_slave_debian "${domain}" "${server_ip}" "${peer_ip}" "${zone_dir}"
        elif [[ "${os_family}" == "rhel" ]]; then
            configure_slave_rhel "${domain}" "${server_ip}" "${peer_ip}" "${zone_dir}"
        fi
    fi
    
    print_info "Validating configuration..."
    if ! validate_role_config; then
        print_fail "Role configuration validation failed - aborting"
        return 1
    fi
    
    print_ok "Role configuration completed successfully"
    return 0
}


# restart and enable the dns service
restart_dns_service() {
    local service_name="${1}"
    
    print_info "Restarting DNS service: ${service_name}"
    
    if systemctl restart "${service_name}" 2>/dev/null; then
        print_ok "Service restarted successfully"
    else
        print_fail "Failed to restart ${service_name}"
        echo "         Check 'systemctl status ${service_name}' for details" >&2
        return 1
    fi
    
    print_info "Enabling service at boot..."
    systemctl enable "${service_name}" >/dev/null 2>&1
    
    sleep 2
    
    if systemctl is-active --quiet "${service_name}"; then
        print_ok "Service is running"
        return 0
    else
        print_fail "Service is not running after restart"
        return 1
    fi
}

# verify dns is listening on lan interfaces
verify_dns_listening() {
    local server_ip="${1}"
    
    print_info "Verifying DNS listening state..."
    
    if ss -tulnp | grep -E ":53 " | grep -qE "(0.0.0.0:53|${server_ip}:53)"; then
        print_ok "DNS listening on LAN interface"
        return 0
    else
        print_fail "DNS not listening on LAN interface"
        echo "         Expected: 0.0.0.0:53 or ${server_ip}:53" >&2
        return 1
    fi
}

# test forward dns lookup
test_forward_lookup() {
    local server_ip="${1}"
    local domain="${2}"
    
    print_info "Testing forward lookup: ${domain}"
    
    if dig @"${server_ip}" "${domain}" +short 2>/dev/null | grep -q "${server_ip}"; then
        print_ok "Forward lookup successful"
        return 0
    else
        print_fail "Forward lookup failed for ${domain}"
        return 1
    fi
}

# for testing reverse dns lookup
test_reverse_lookup() {
    local server_ip="${1}"
    local domain="${2}"
    
    print_info "Testing reverse lookup: ${server_ip}"
    
    if dig @"${server_ip}" -x "${server_ip}" +short 2>/dev/null | grep -q "ns1.${domain}"; then
        print_ok "Reverse lookup successful"
        return 0
    else
        print_fail "Reverse lookup failed for ${server_ip}"
        return 1
    fi
}

# verify slave zone transfer completion
verify_slave_zone_transfer() {
    local server_ip="${1}"
    local domain="${2}"
    
    print_info "Verifying slave zone transfer..."
    
    if dig @"${server_ip}" "${domain}" SOA +short 2>/dev/null | grep -q "ns1.${domain}"; then
        print_ok "Zone transfer successful"
        return 0
    else
        print_fail "Zone transfer not complete or zone not loaded"
        return 1
    fi
}

#  all verification tests for master role
verify_master_operation() {
    local server_ip="${1}"
    local domain="${2}"
    
    print_subsection "Master DNS Verification"
    
    if ! verify_dns_listening "${server_ip}"; then
        return 1
    fi
    
    if ! test_forward_lookup "${server_ip}" "${domain}"; then
        return 1
    fi
    
    if ! test_reverse_lookup "${server_ip}" "${domain}"; then
        return 1
    fi
    
    print_ok "All master verification tests passed"
    return 0
}

# all verification tests for slave role
verify_slave_operation() {
    local server_ip="${1}"
    local domain="${2}"
    
    print_subsection "Slave DNS Verification"
    
    if ! verify_dns_listening "${server_ip}"; then
        return 1
    fi
    
    if ! verify_slave_zone_transfer "${server_ip}" "${domain}"; then
        return 1
    fi
    
    if ! test_forward_lookup "${server_ip}" "${domain}"; then
        return 1
    fi
    
    if ! test_reverse_lookup "${server_ip}" "${domain}"; then
        return 1
    fi
    
    print_ok "All slave verification tests passed"
    return 0
}

#display final deployment summary
print_deployment_summary() {
    local role="${1}"
    local domain="${2}"
    local server_ip="${3}"
    local peer_ip="${4}"
    
    echo "" >&2
    print_section "DNS Deployment Successful"
    echo "" >&2
    echo "  Role        : ${role}" >&2
    echo "  Domain      : ${domain}" >&2
    echo "  Server IP   : ${server_ip}" >&2
    echo "  Peer IP     : ${peer_ip}" >&2
    echo "" >&2
    echo "────────────────────────────────────────────────────────────────" >&2
    echo "  Verification Commands" >&2
    echo "────────────────────────────────────────────────────────────────" >&2
    echo "" >&2
    echo "  dig @${server_ip} ${domain}" >&2
    echo "  dig @${server_ip} -x ${server_ip}" >&2
    echo "  dig @${server_ip} ${domain} AXFR" >&2
    echo "" >&2
    echo "════════════════════════════════════════════════════════════════════════════════" >&2
    echo "" >&2
}

# start service and verify complete dns operation
start_and_verify_dns() {
    local role="${1}"
    local domain="${2}"
    local server_ip="${3}"
    local peer_ip="${4}"
    local service_name="${5}"
    
    print_section "Service Startup and Verification"
    
    if ! restart_dns_service "${service_name}"; then
        print_fail "Service startup failed"
        return 1
    fi
    
    if [[ "${role}" == "master" ]]; then
        if ! verify_master_operation "${server_ip}" "${domain}"; then
            print_fail "Master verification failed"
            return 1
        fi
    elif [[ "${role}" == "slave" ]]; then
        if ! verify_slave_operation "${server_ip}" "${domain}"; then
            print_fail "Slave verification failed"
            return 1
        fi
    else
        print_fail "Invalid role: ${role}"
        return 1
    fi
    
    print_deployment_summary "${role}" "${domain}" "${server_ip}" "${peer_ip}"
    
    return 0
}


# collect deployment parameters/input 
collect_user_input() {
    print_section "Configuration Input"
    
    echo "" >&2
    while true; do
        read -p "  Enter DNS role (master/slave): " ROLE
        ROLE=$(echo "${ROLE}" | tr '[:upper:]' '[:lower:]')
        if [[ "${ROLE}" == "master" || "${ROLE}" == "slave" ]]; then
            break
        else
            print_warn "Invalid role. Please enter 'master' or 'slave'"
        fi
    done
    
    echo "" >&2
    read -p "  Enter domain name (e.g., example.local): " DOMAIN
    
    SERVER_IP=$(select_local_ip)
    
    echo "" >&2
    while true; do
        read -p "  Enter peer DNS server IP address: " PEER_IP
        if validate_ipv4_format "${PEER_IP}"; then
            break
        fi
    done
    
    print_subsection "Configuration Summary"
    echo "" >&2
    echo "  Role       : ${ROLE}" >&2
    echo "  Domain     : ${DOMAIN}" >&2
    echo "  Server IP  : ${SERVER_IP}" >&2
    echo "  Peer IP    : ${PEER_IP}" >&2
    echo "" >&2
    
    while true; do
        read -p "  Proceed with this configuration? (yes/no): " CONFIRM
        CONFIRM=$(echo "${CONFIRM}" | tr '[:upper:]' '[:lower:]')
        
        if [[ "${CONFIRM}" == "yes" ]]; then
            break
        elif [[ "${CONFIRM}" == "no" ]]; then
            print_info "Configuration cancelled by user"
            exit 0
        else
            print_warn "Please enter 'yes' or 'no'"
        fi
    done
    
    export ROLE
    export DOMAIN
    export SERVER_IP
    export PEER_IP
}


#main execution flow
main() {
    print_banner
    
    print_section "System Initialization"
    
    print_info "Checking root privileges..."
    check_root_privileges
    
    print_info "Detecting operating system..."
    configure_os_variables
    print_environment_summary
    
    collect_user_input
    
    print_section "BIND Installation and Configuration"
    
    if ! install_bind_packages; then
        print_fail "BIND installation failed"
        exit 1
    fi
    
    if ! configure_bind_listening; then
        print_fail "BIND listening configuration failed"
        exit 1
    fi
    
    if [[ "${ROLE}" == "master" ]]; then
        if ! generate_dns_zones "${DOMAIN}" "${SERVER_IP}" "${ZONE_DIR}" "${OS_FAMILY}"; then
            print_fail "Zone generation failed"
            exit 1
        fi
    fi
    
    if ! configure_dns_role "${ROLE}" "${DOMAIN}" "${SERVER_IP}" "${PEER_IP}" "${ZONE_DIR}" "${OS_FAMILY}"; then
        print_fail "Role configuration failed"
        exit 1
    fi
    
    if ! start_and_verify_dns "${ROLE}" "${DOMAIN}" "${SERVER_IP}" "${PEER_IP}" "${SERVICE_NAME}"; then
        print_fail "DNS verification failed"
        exit 1
    fi
}

main