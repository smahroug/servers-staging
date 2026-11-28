#!/bin/bash

# Docker Deployment Validation Script
# This script helps validate the Ansible deployment setup

set -e

echo "=== Docker Ansible Deployment Validation ==="
echo

# Check if we're in the correct directory
if [ ! -f "playbook.yml" ]; then
    echo "❌ Error: playbook.yml not found. Please run this script from the docker directory."
    exit 1
fi

echo "✅ Playbook file found"

# Check Ansible installation
if ! command -v ansible-playbook &> /dev/null; then
    echo "❌ Error: ansible-playbook command not found. Please install Ansible."
    exit 1
fi

echo "✅ Ansible is installed"

# Check required Ansible collections
required_collections=("community.docker" "community.general" "community.crypto")
for collection in "${required_collections[@]}"; do
    if ansible-galaxy collection list 2>/dev/null | grep -qE "^${collection}[[:space:]]"; then
        echo "✅ Collection $collection is installed"
    else
        echo "❌ Collection $collection is missing"
        echo "   Run: ansible-galaxy collection install -r requirements.yml"
        exit 1
    fi
done

# Validate playbook syntax
echo "🔍 Validating playbook syntax..."
if ansible-playbook --syntax-check playbook.yml; then
    echo "✅ Playbook syntax is valid"
else
    echo "❌ Playbook syntax validation failed"
    exit 1
fi

# Check inventory file
if [ ! -f "inventory/hosts.yml" ]; then
    echo "❌ Error: inventory/hosts.yml not found"
    exit 1
fi

echo "✅ Inventory file found"

# Check role structure
required_dirs=("roles/docker/tasks" "roles/docker/handlers" "roles/docker/templates" "roles/docker/defaults" "roles/docker/vars" "roles/keycloak/tasks" "roles/keycloak/handlers" "roles/keycloak/defaults")
for dir in "${required_dirs[@]}"; do
    if [ -d "$dir" ]; then
        echo "✅ Directory $dir exists"
    else
        echo "❌ Required directory $dir is missing"
        exit 1
    fi
done

# Check required files
required_files=("roles/docker/tasks/main.yml" "roles/docker/handlers/main.yml" "roles/docker/templates/daemon.json.j2" "roles/keycloak/tasks/main.yml" "roles/keycloak/handlers/main.yml" "requirements.yml")
for file in "${required_files[@]}"; do
    if [ -f "$file" ]; then
        echo "✅ File $file exists"
    else
        echo "❌ Required file $file is missing"
        exit 1
    fi
done

echo
echo "🎉 All validation checks passed!"
echo
echo "Next steps:"
echo "1. Configure your inventory in inventory/hosts.yml with actual server IPs"
echo "2. Test connectivity: ansible -i inventory/hosts.yml docker_servers -m ping"
echo "3. Run the playbook: ansible-playbook -i inventory/hosts.yml playbook.yml"
echo "4. Test Docker: ssh user@<server-ip> 'docker run hello-world'"
echo
