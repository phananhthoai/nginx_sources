#!/usr/bin/env bash

set -ex

docker build --secret id=maxmind_account,env=MAXMIND_ACCOUNT_ID --secret id=maxmind_license,env=MAXMIND_LICENSE_KEY --build-arg GEOIP_DB_DATE=$(date +%F) -t harbor.hellking.dev/devops/nginx-proxy-geoip:0.0.2 .
