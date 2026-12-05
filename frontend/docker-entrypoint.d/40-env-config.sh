#!/bin/sh
# Gera o env-config.js em tempo de execução a partir das variáveis de ambiente do container.
# Assim a VITE_API_URL pode vir de um ConfigMap sem precisar rebuildar a imagem.
set -e
cat > /usr/share/nginx/html/env-config.js <<EOT
window.__ENV__ = { VITE_API_URL: "${VITE_API_URL:-}" };
EOT
