# Chapter 11b: Kubernetes by hand

Goal: let Kubernetes do the work it's made for. TaskFlow runs as a **Deployment** (always 2 copies), heals itself, scales,
gets one fixed name (**Service**), updates without downtime (**rolling update**), rolls back a broken update, and survives
node maintenance (**drain**). Everything by hand with `kubectl`, so you understand what GitOps automates in chapter 12.
Region: **eu-north-1 (Stockholm)**. Cost: the cluster from chapter 11 (about $0.30 an hour on top of chapter 10). Scale to 0 or destroy at the end.
Shell: **PowerShell** (Windows). Run every command yourself, in order.
Before you start: chapter 11 works for you (cluster `awsdp-eks`, namespace `taskflow`, the `artifactory` pull secret, the first pod).

## Words you'll need
| Word | Plain meaning |
|---|---|
| Deployment | a standing order: "always keep N copies of this pod running" |
| ReplicaSet | the Deployment's helper that counts the pods and starts or stops them |
| Service | one fixed name and address in front of pods that come and go |
| Rolling update | replace the pods one by one: a new one must be ready before an old one stops |
| Rollout undo | go back to the previous version of the Deployment |
| Drain / uncordon | move all pods off a node for maintenance / let pods onto it again |

## The files
```
k8s\ch11b\deployment.yaml   2 replicas, rolling update (maxSurge 1, maxUnavailable 0), spread over the nodes,
                            readiness check, CPU/memory requests and a memory limit, the artifactory pull secret
k8s\ch11b\service.yaml      Service "taskflow": port 80 -> container port 8080, for every ready pod with app=taskflow
```
Set the image tag in `deployment.yaml` to the one your main pipeline pushed (as in chapter 11).

## 0. Every new PowerShell window
```powershell
cd D:\Projects\aws-devops-platform
$env:AWS_PROFILE = "awsdp"; $env:AWS_REGION = "eu-north-1"
kubectl config current-context        # awsdp
```

## 1. A bare pod stays gone
```powershell
kubectl -n taskflow delete pod taskflow
kubectl -n taskflow get pods
kubectl -n taskflow get events --sort-by=.lastTimestamp
```
Expected: `No resources found`. The events show its whole life: Scheduled, Pulled, Created, Started, Killing. Nobody starts it again.

## 2. A Deployment: two copies
```powershell
kubectl apply -f .\k8s\ch11b\deployment.yaml
kubectl -n taskflow get pods -o wide -w        # Ctrl+C when both are 1/1
```
Expected: two pods `taskflow-<hash>-<id>`, both `1/1 Running` after about 20 seconds, **one on each node**, each with its own IP in the VPC.

## 3. Self-healing
```powershell
kubectl -n taskflow get pods
kubectl -n taskflow delete pod <one of the two names> --wait=false
kubectl -n taskflow get pods -w
```
Expected: one pod `Terminating`, a new one `ContainerCreating` -> `Running`; about 15 seconds later there are two again.
Nobody did anything: the ReplicaSet counted one, wanted two, started one.

## 4. Scaling
```powershell
kubectl -n taskflow scale deployment taskflow --replicas=4
kubectl -n taskflow get pods -o wide
kubectl -n taskflow scale deployment taskflow --replicas=2
kubectl -n taskflow get pods
```
Expected: 4 pods after about 20 seconds, two per node. Back to 2: Kubernetes removes the **newest** pods and keeps the oldest.

## 5. A Service: one fixed name
```powershell
kubectl apply -f .\k8s\ch11b\service.yaml
kubectl -n taskflow get service taskflow
kubectl -n taskflow get endpointslices
kubectl -n taskflow run client --rm -it --image=curlimages/curl --restart=Never --command -- sh
```
Inside the test pod:
```sh
curl -s -X POST http://taskflow/api/tasks -H "Content-Type: application/json" -d '{"title":"Via the Service"}'
for i in 1 2 3 4 5 6; do curl -s http://taskflow/api/tasks; echo; done
exit
```
Expected: `ClusterIP`, port `80/TCP`; the endpoints are the two pod IPs on port 8080. The six calls: mostly `[]`, sometimes our task.
Every copy has its own memory (H2). The data must live outside the pods: in RDS (chapter 12).

## 6. A rolling update, and a broken one
```powershell
kubectl -n taskflow rollout restart deployment taskflow
kubectl -n taskflow get pods -w                  # Ctrl+C when the old pods are gone
kubectl -n taskflow get replicaset
kubectl -n taskflow rollout history deployment taskflow
```
Expected: a new pod starts; only when it's `1/1` does an old one stop; always two ready pods. The old ReplicaSet stays with `0` pods, for a rollback.

Now a broken update (a tag that doesn't exist):
```powershell
kubectl -n taskflow set image deployment/taskflow api=<artifactory>/taskflow-docker-local/taskflow-api:does-not-exist
kubectl -n taskflow get pods
kubectl -n taskflow rollout status deployment taskflow --timeout=20s
kubectl -n taskflow rollout undo deployment taskflow
kubectl -n taskflow get pods
```
Expected: one new pod `0/1 ImagePullBackOff`, the **two old pods keep running** (maxUnavailable 0). `rollout status` ends with
`timed out waiting for the condition`; `rollout undo` -> `rolled back`, two healthy pods. The warning about `kubectl apply` means:
the cluster now differs from the file in Git. Chapter 12 (GitOps) fixes that for good.

## 7. Node maintenance: drain and uncordon
```powershell
kubectl -n taskflow get pods -o wide
kubectl drain <node name> --ignore-daemonsets --delete-emptydir-data
kubectl get nodes
kubectl -n taskflow get pods -o wide
kubectl uncordon <node name>
kubectl get nodes
```
Expected: the node is `Ready,SchedulingDisabled`, its TaskFlow pod is evicted and a replacement starts on the other node.
After `uncordon`: `Ready` again, but the pods **don't move back** on their own.

## 8. Stop or destroy
Short break: scale the node group to 0 (chapter 11, step 6). End of the day: `terraform -chdir=terraform/envs/lab destroy`.

## Pitfalls we hit
- **`rollout status` without `--timeout`** waits up to 10 minutes on a broken update. Use `--timeout=20s` to see it fail fast.
- **`uncordon` didn't move the pod back**: by design. Kubernetes doesn't rebalance running pods; new pods go to the reopened node.
- **The six calls through the Service return different lists**: each pod has its own in-memory database. Not a bug: it shows why data belongs in RDS.
- **`Warning: ... previously managed with 'kubectl apply'`** after `rollout undo`: the cluster and Git now disagree. Apply the file again, or let GitOps do it.
