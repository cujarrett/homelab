# Post-Quantum

Someone can record encrypted traffic today and decrypt it once a quantum computer exists. ML-KEM is a key exchange built to resist that. Most links here pair it with a classical one, as `X25519MLKEM768` in TLS and `mlkem768x25519-sha256` in SSH.

# Protected links

These links negotiate a post-quantum key exchange. Most get it from Go 1.24+ and OpenSSH 10 defaults. Only Traefik and the mesh need a setting here.

| Link | What provides it |
|---|---|
| Browser to the public sites | Cloudflare's edge |
| Cloudflare to the cluster | `cloudflared` lists `X25519MLKEM768` first by default |
| Any client to Traefik | Traefik's default, plus a TLS 1.3 minimum in [cluster/argocd/traefik.yaml](../cluster/argocd/traefik.yaml) |
| Pod to pod inside the Istio mesh | `COMPLIANCE_POLICY: pqc` on istiod in [cluster/argocd/istio.yaml](../cluster/argocd/istio.yaml) |
| `kubectl` to the Kubernetes API | Go's default |
| SSH to node 1 | OpenSSH's default |
| `git` to GitHub over SSH | OpenSSH's default, so local clones use `git@github.com` remotes |
| Cluster to AWS (STS, S3, DynamoDB, SSM, RDS) | The Go clients and AWS's endpoints |
| Cluster to the Cloudflare API, Discord and Tailscale's control plane | The Go clients and those endpoints |
| The Go services in [AGENTS.md](../AGENTS.md#go-app-conventions) | Go's default. None of them sets `CurvePreferences` |

TLS 1.2 has no post-quantum key exchange, so Traefik and the mesh require TLS 1.3.

# Outside services

Each outside service picks its own key exchange. GitHub over HTTPS, GHCR, Quay and Microsoft sign-in pick a classical one.

The [Post-Quantum dashboard](https://grafana.local.lab/d/homelab-post-quantum/post-quantum) reads each one's key exchange every two minutes. Its targets are the `post-quantum-outside` Probe in [blackbox-exporter-probe.yaml](../cluster/monitoring/blackbox-exporter-probe.yaml). The Homelab dashboard counts the ones still waiting.

# Plain-text links

These links carry no encryption at all. They stay inside VLAN 10.

| Link | Why it is plain text |
|---|---|
| Traefik to app pods | Traefik runs outside the mesh and calls apps on their plain-text ports |
| Pods outside the mesh | Cilium carries their traffic between nodes as sent |
| NATS | Clients and the three servers talk without TLS |

# Certificates

Every certificate and host key here has a classical signature. A recording can't exploit a signature. It matters only once someone can forge one during a live connection. Each moves to ML-DSA, the post-quantum signature, when its issuer offers it.

[NIST's schedule](https://csrc.nist.gov/projects/crypto-transitions/timelines) ends new P-256 and Ed25519 signatures after 2027. P-384 and RSA-2048 stay acceptable through 2028. So the Traefik and Garage certificates use P-384.

| Where | Certificate or key |
|---|---|
| Public sites | ECDSA P-256 certificates from Let's Encrypt at Cloudflare's edge, and an ECDSA P-384 Let's Encrypt certificate on Traefik |
| Garage's S3 endpoint | An ECDSA P-384 Let's Encrypt certificate |
| `*.local.lab` | An ECDSA P-256 CA from cert-manager, valid 10 years, signing an ECDSA P-384 certificate on Traefik |
| SPIRE | An ECDSA P-256 CA, valid 1 year, signing 4-hour workload certificates. An RSA-2048 key signs JWTs for AWS and Entra |
| Istio mesh | An RSA-2048 CA from istiod, valid 10 years, signing each sidecar's certificate |
| Kubernetes API | An ECDSA P-256 CA per cluster from Talos, valid 10 years |
| Talos API | An Ed25519 CA from Talos, valid 10 years |
| Service-account tokens | An RSA key that Talos generates |
| Node 1 | An Ed25519 SSH host key, and an Ed25519 login key on the Mac |

# Stored data

Symmetric ciphers such as AES-256 and ChaCha20 keep their strength against a quantum computer.

- Cluster backups: `age` encrypts them from a passphrase, with no public key. See [backup-cluster-state.sh](../scripts/cluster-backup/backup-cluster-state.sh).
- Kubernetes Secrets: Talos encrypts them in etcd with a symmetric key. The key sits on the control-plane VM, next to etcd.

# Checking a link

Each check prints the key exchange a link negotiated. The TLS checks need OpenSSL 3.5 or newer. For an outside service, run the first check with its hostname, such as `github.com:443`.

```bash
# Traefik. Prints "Negotiated TLS1.3 group: X25519MLKEM768".
echo | openssl s_client -connect argocd.local.lab:443 -groups X25519MLKEM768:X25519 2>/dev/null | grep 'Negotiated TLS1.3 group'

# Traefik refuses TLS 1.2. Prints "alert protocol version".
echo | openssl s_client -tls1_2 -connect argocd.local.lab:443 2>&1 | grep 'alert'

# SSH to node 1. Prints "kex: algorithm: mlkem768x25519-sha256".
ssh -v root@node-1 true 2>&1 | grep 'kex: algorithm'

# cloudflared. Each connection logs its curve list.
kubectl logs -n cloudflare deploy/cloudflared | grep 'curve preferences'

# Mesh, from a throwaway pod against a mesh pod's IP and app port.
# Offering only X25519 ends in "alert handshake failure".
kubectl run pq --rm -i --restart=Never --image=alpine:3.25 --command -- sh -c \
  'apk add -q openssl && echo | openssl s_client -connect <pod-ip>:<port> -alpn istio -groups X25519MLKEM768 2>&1 | grep "Negotiated TLS1.3 group"'
```
