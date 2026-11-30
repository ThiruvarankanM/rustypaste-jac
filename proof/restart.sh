#!/bin/sh
cd "$(dirname "$0")"
for p in 8701 8702; do kill $(lsof -tiTCP:$p -sTCP:LISTEN) 2>/dev/null; done
sleep 1
rm -rf ref-upload
(CONFIG=ref-config.toml nohup rustypaste > ref.log 2>&1 &)
(cd .. && JAC_RUSTYPASTE_LISTEN=127.0.0.1:8702 RP_AUTH_TOKENS=tok RP_DELETE_TOKENS=del nohup neojac run rustypaste --fresh > proof/jac.log 2>&1 &)
for i in $(seq 1 40); do curl -s -o /dev/null localhost:8702/ && curl -s -o /dev/null localhost:8701/ && exit 0; sleep 1; done
echo "start failed"; exit 1
