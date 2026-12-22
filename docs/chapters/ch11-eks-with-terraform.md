# Chapter 11: EKS with Terraform

Goal: a **Kubernetes cluster on Amazon EKS**, built with Terraform, locked down (API only from your IP, only your AWS identity
is admin), and the first proof that it works: **TaskFlow's image from our own Artifactory, running in a pod**.
Region: **eu-north-1 (Stockholm)**. Cost: EKS adds about **$0.30 an hour** (control plane $0.10 + 2 nodes c7i-flex.large),
on top of chapter 10. Creating the cluster takes 15 to 20 minutes. Destroy (or scale the nodes to 0) at the end.
Shell: **PowerShell** (Windows). Run every command yourself, in order.
Before you start: chapter 10 works for you, **Docker Desktop** is running, and `kubectl` works (`kubectl version --client`;
Docker Desktop brings one).

## Words you'll need
| Word | Plain meaning |
|---|---|
| Kubernetes | software that runs containers on a group of servers, restarts them, and spreads them out |
| Cluster | one Kubernetes installation: a control plane plus worker nodes |
| Control plane | the brain (API server, scheduler, database). On EKS, AWS runs it for you |
| Node | a worker server that runs the containers. Ours: EC2 in a managed node group |
| Pod | the smallest unit Kubernetes runs: one or more containers that belong together |
| Namespace | a separate area inside the cluster, e.g. `kube-system` (AWS's parts) and `taskflow` (ours) |
| kubectl | the command-line tool to talk to the cluster |
| Access entry | EKS's list of which AWS identities may use the cluster, and as what |

## The files
```
terraform\modules\eks\          cluster role, log group (1 day), aws_eks_cluster (Kubernetes 1.35, authentication mode API,
                                public endpoint only for your IP, private endpoint on), node role (4 policies), launch template
                                (IMDSv2, user data: containerd may pull from Artifactory over HTTP), managed node group
                                (2 x c7i-flex.large, Amazon Linux 2023, min 0 max 3), add-ons vpc-cni, kube-proxy, coredns
terraform\envs\lab\             module "eks" (switches enable_eks + eks_admin_cidr); the tools server also lets the cluster
                                in on 8082 (Artifactory) and 8200 (Vault); outputs eks_cluster_name, eks_kubeconfig_command
k8s\ch11-first-pod.yaml         the first pod: TaskFlow from Artifactory, with a readiness check and resource limits
```

## 0. Every new PowerShell window
As in chapter 8 (profile, region, `ANSIBLE_SSM_BUCKET`, `GITLAB_BACKUP_BUCKET`).

## 1. Everything from chapter 10 back
Chapter 10 steps 1 to 3 (with `enable_database = true`) and a green pipeline on main, so Artifactory holds a TaskFlow image.

## 2. The cluster
Find your public IP and put it into `terraform.tfvars`:
```powershell
curl.exe -s https://checkip.amazonaws.com
```
```
enable_eks     = true
eks_admin_cidr = "<your IP>/32"
```
```powershell
terraform -chdir=terraform/envs/lab init "-backend-config=backend.hcl"     # new module block
terraform -chdir=terraform/envs/lab plan "-out=tfplan"
terraform -chdir=terraform/envs/lab apply "tfplan"
```
Expected: `Plan: 16 to add`, then about 10 minutes for the cluster and 2 to 5 minutes for the node group.
**On a new AWS account, check the vCPU limit first** (see the pitfalls): GitLab, runner, tools and quality already use 8 vCPUs.

## 3. First contact
```powershell
aws eks update-kubeconfig --name awsdp-eks --alias awsdp     # writes the cluster into ~\.kube\config, context "awsdp"
kubectl config current-context
kubectl get nodes -o wide
kubectl get pods -A
kubectl cluster-info
```
Expected: 2 nodes `Ready`, `v1.35.x-eks`, Amazon Linux 2023, in two different subnets; in `kube-system` 2 x `aws-node`,
2 x `kube-proxy`, 2 x `coredns`, all `Running`.

## 4. Who may use the cluster?
```powershell
aws eks describe-cluster --name awsdp-eks --query "cluster.resourcesVpcConfig.{public:endpointPublicAccess,private:endpointPrivateAccess,allowed:publicAccessCidrs}" --output json
aws eks list-access-entries --cluster-name awsdp-eks --query "accessEntries" --output text | ForEach-Object { $_ -replace '\d{12}', '<account>' }
kubectl auth can-i '*' '*'
```
Expected: `allowed` holds only your IP /32; three access entries (EKS's own service role, the node role, your role); `yes`.

## 5. The first pod, from Artifactory
Artifactory needs a login, so the cluster gets the `gitlab-ci` user's password as a Secret (from SSM, never shown, never in Git):
```powershell
kubectl create namespace taskflow
$pw = aws ssm get-parameter --name /tools/awsdp/artifactory-ci-password --with-decryption --query Parameter.Value --output text
kubectl -n taskflow create secret docker-registry artifactory --docker-server=10.20.128.50:8082 --docker-username=gitlab-ci --docker-password=$pw
Remove-Variable pw
kubectl apply -f k8s/ch11-first-pod.yaml          # set the image tag to the one your main pipeline pushed
kubectl -n taskflow get pods -w                   # ContainerCreating -> Running 0/1 -> 1/1, then Ctrl+C
```
Call it through a tunnel (window 1 keeps it open):
```powershell
kubectl -n taskflow logs taskflow --tail=15
kubectl -n taskflow port-forward pod/taskflow 18080:8080
```
Window 2:
```powershell
Invoke-RestMethod http://localhost:18080/actuator/health
Invoke-RestMethod -Method Post http://localhost:18080/api/tasks -ContentType "application/json" -Body (@{ title = "Hello from EKS" } | ConvertTo-Json)
Invoke-RestMethod http://localhost:18080/api/tasks
```
Expected: `UP`, then task 1 "Hello from EKS", `TODO`, `MEDIUM`. This pod still uses the built-in H2 database; the connection to RDS
comes with GitOps in chapter 12.

## 6. Push, then stop or destroy
```powershell
git add terraform/modules/eks terraform/envs/lab k8s
git commit -m "Chapter 11: EKS cluster with Terraform, first TaskFlow pod from Artifactory"
git push origin main
```
Pause: scale the node group to 0 (`aws eks update-nodegroup-config ... desiredSize=0`); the control plane still costs $0.10 an hour.
Finished: `terraform -chdir=terraform/envs/lab destroy` and the checks from chapter 6.

## Pitfalls we hit
- **The node group hung for many minutes, then `VcpuLimitExceeded`**: new accounts may run only **8 vCPUs** of on-demand EC2.
  GitLab, runner, tools and quality already used 8. We stopped the quality server and the runner, and asked for 16 in
  Service Quotas (*Running On-Demand Standard instances*). The node group then finished on its own.
- **`winget` not found**: no need to install kubectl separately, Docker Desktop brings one.
- **The example IP was pasted literally** (`YOUR.IP/32`): Terraform's validation stopped it. Use your real IP from checkip.
- **`curl.exe` POST gave `400 Bad Request`**: Windows PowerShell 5.1 breaks the `\"` quotes inside JSON on the way to external
  programs. Use `Invoke-RestMethod` with `ConvertTo-Json`: PowerShell builds the JSON itself.
- **Port 8080 or 5432 already used on your PC**: forward to free ports (18080, 15432); the left number is your PC, the right one the pod.
