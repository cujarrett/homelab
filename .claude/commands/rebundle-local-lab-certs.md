---
description: Rebundle local.lab TLS cert chains so iOS trusts them after a leaf cert renewal
---

cert-manager writes a renewed leaf cert without its CA, and iOS then rejects the chain. Append the CA to every secret the local CA issued.

```bash
CA=$(kubectl get secret local-lab-ca-secret -n cert-manager -o jsonpath='{.data.tls\.crt}' | base64 -d)
for ns_secret in $(kubectl get certificates.cert-manager.io -A -o json \
  | python3 -c "import json,sys; [print(c['metadata']['namespace']+'/'+c['spec']['secretName']) for c in json.load(sys.stdin)['items'] if c['spec']['issuerRef']['name']=='local-lab-ca-issuer']"); do
  ns=${ns_secret%%/*}; secret=${ns_secret##*/}
  LEAF=$(kubectl get secret "$secret" -n "$ns" -o jsonpath='{.data.tls\.crt}' 2>/dev/null | base64 -d)

  # Empty: patching would leave a CA-only chain and take the host offline.
  if [ -z "$LEAF" ]; then echo "SKIP $ns_secret - not found"; continue; fi

  # Already bundled: appending again stacks duplicate CA copies.
  if [ "$(printf '%s' "$LEAF" | grep -c 'BEGIN CERTIFICATE')" -gt 1 ]; then
    echo "SKIP $ns_secret - already bundled"; continue
  fi

  CHAIN=$(printf '%s\n%s\n' "$LEAF" "$CA" | base64 | tr -d '\n')
  kubectl patch secret "$secret" -n "$ns" --type='json' -p="[{\"op\":\"replace\",\"path\":\"/data/tls.crt\",\"value\":\"$CHAIN\"}]"
done
```

Then verify a host is serving the full chain:

```bash
echo | openssl s_client -connect grafana.local.lab:443 -showcerts 2>/dev/null | grep -c "BEGIN CERTIFICATE"
# Should output 2
```

## Trusting the CA on a device

A "connection not private" warning after rebundling means the device does not trust the CA. Export only `tls.crt`. The `tls.key` beside it is the CA private key.

```bash
kubectl get secret local-lab-ca-secret -n cert-manager -o jsonpath='{.data.tls\.crt}' | base64 -d \
  > ~/Desktop/local-lab-ca.crt
```

- macOS: `sudo security add-trusted-cert -d -r trustRoot -k /Library/Keychains/System.keychain ~/Desktop/local-lab-ca.crt`
- iOS: AirDrop the file, then Settings, General, VPN & Device Management, Install. Then turn on full trust under Settings, General, About, Certificate Trust Settings.

Quit the browser fully afterwards. It caches trust decisions.

## Replacing a rotated CA on macOS

Compare the cluster's CA with the keychain's.

```bash
kubectl get secret local-lab-ca-secret -n cert-manager -o jsonpath='{.data.tls\.crt}' | base64 -d \
  | openssl x509 -noout -dates -fingerprint
security find-certificate -a -c local-lab-ca -p /Library/Keychains/System.keychain \
  | openssl x509 -noout -dates -fingerprint
```

Different fingerprints means the Mac still trusts a rotated-out CA. Add the new one as above, then delete the rest.

```bash
# Collect every stale hash first. The list shifts as entries are removed.
NEW=$(openssl x509 -in ~/Desktop/local-lab-ca.crt -noout -fingerprint | sed 's/.*=//; s/://g')
STALE=$(security find-certificate -a -c local-lab-ca -Z /Library/Keychains/System.keychain \
  | awk '/^SHA-1 hash: /{print $3}' | grep -v "$NEW")
for hash in $STALE; do
  sudo security delete-certificate -Z "$hash" /Library/Keychains/System.keychain
done
```

Confirm exactly one CA is trusted and it matches the cluster:

```bash
security find-certificate -a -c local-lab-ca -Z /Library/Keychains/System.keychain \
  | grep -c "SHA-1 hash"   # should output 1
echo | openssl s_client -connect grafana.local.lab:443 -servername grafana.local.lab 2>&1 \
  | grep "Verify return code"   # should output 0 (ok)
```
