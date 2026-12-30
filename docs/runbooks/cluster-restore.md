# Restore a Cluster

Each cluster keeps its whole state in etcd, on its control-plane VM. [backup-cluster-state.sh](../../scripts/cluster-backup/backup-cluster-state.sh) saves a snapshot of it. Its closing output says how to decrypt a backup.

## Check a backup

This starts a copy on the Mac with only etcd and an API server. No controller runs and the network has no way out, so the copy can't change anything real. fleet-hub is the example.

For workloads-prod-a, use `etcd.snapshot` and `/talos/workloads-prod-a/secrets/secrets`.

1. Go to the folder that holds the snapshot, and read the key that encrypts Secrets. It unlocks every Secret in the backup, so the last step deletes it.

   ```bash
   cd ~/Desktop/unencrypted-backup
   umask 077
   KEY=$(aws ssm get-parameter --profile admin --region us-east-1 --name /talos/fleet-hub/secrets/secrets \
     --with-decryption --query Parameter.Value --output text | awk '/secretboxencryptionsecret/ {print $2}')
   mkdir drill
   openssl genrsa -out drill/sa.key 2048
   echo "drill-token,drill,drill,system:masters" > drill/tokens.csv
   cat > drill/encryption.yaml <<YAML
   apiVersion: apiserver.config.k8s.io/v1
   kind: EncryptionConfiguration
   resources:
     - resources: [secrets]
       providers:
         - secretbox: {keys: [{name: key2, secret: "$KEY"}]}
         - identity: {}
   YAML
   ```

2. Restore the snapshot and start the copy. The first two lines match its versions to the live cluster.

   ```bash
   ETCD=registry.k8s.io/etcd:$(talosctl --talosconfig ~/.talos/fleet-hub/talosconfig -n 192.168.10.140 -e 192.168.10.140 etcd status | awk 'NR == 2 {print $(NF-1)}')-0
   K8S=$(kubectl --context fleet-hub version -o json | jq -r .serverVersion.gitVersion)
   docker network create --internal drill
   docker run --rm --network none -v "$PWD":/backup:ro -v drill:/data --entrypoint etcdutl $ETCD \
     snapshot restore /backup/fleet-hub-etcd.snapshot --data-dir /data/etcd
   docker run -d --name drill-etcd --network drill -v drill:/data --entrypoint etcd $ETCD \
     --data-dir /data/etcd --listen-client-urls http://0.0.0.0:2379 --advertise-client-urls http://drill-etcd:2379
   docker run -d --name drill-api --network drill -v "$PWD/drill":/drill:ro registry.k8s.io/kube-apiserver:$K8S kube-apiserver \
     --etcd-servers=http://drill-etcd:2379 --encryption-provider-config=/drill/encryption.yaml \
     --token-auth-file=/drill/tokens.csv --authorization-mode=RBAC --cert-dir=/tmp \
     --service-account-issuer=drill --service-account-key-file=/drill/sa.key --service-account-signing-key-file=/drill/sa.key \
     --service-cluster-ip-range=10.96.0.0/12 --advertise-address=192.0.2.1 --endpoint-reconciler-type=none
   ```

3. Wait half a minute, then compare the copy with the live cluster. The counts should match, apart from changes since the backup.

   ```bash
   copy() { docker run --rm --network drill registry.k8s.io/kubectl:$K8S --server=https://drill-api:6443 --insecure-skip-tls-verify --token=drill-token "$@"; }
   for kind in namespaces deployments customresourcedefinitions secrets; do
     echo "$kind: copy $(copy get $kind -A -o name | wc -l), live $(kubectl --context fleet-hub get $kind -A -o name | wc -l)"
   done
   ```

   A `StorageReadError` on Secrets means the key is wrong.

4. Delete the copy, the key and the decrypted backup.

   ```bash
   docker rm -f drill-api drill-etcd; docker volume rm drill; docker network rm drill
   cd ~ && rm -rf ~/Desktop/unencrypted-backup
   ```

## Restore the real cluster

Follow Talos's [disaster recovery guide](https://docs.siderolabs.com/talos/v1.15/build-and-extend-talos/cluster-operations-and-maintenance/disaster-recovery), with the snapshot from the backup.

- **What it does:** replaces the cluster's whole state with the snapshot. Anything created since then is gone from Kubernetes, but still exists in AWS and Entra.
- **New VM:** give it the same Talos config first, because that holds the key that encrypts Secrets.
