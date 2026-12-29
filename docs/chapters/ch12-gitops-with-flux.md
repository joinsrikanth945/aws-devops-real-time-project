# Chapter 12: GitOps with Flux

Goal: nobody runs `kubectl apply` for TaskFlow any more. **Flux**, inside the cluster, watches TaskFlow's repository in GitLab
and keeps the cluster equal to `k8s/apps/taskflow` on `main`. A merged merge request deploys; a manual change in the cluster is
put back. And TaskFlow finally keeps its data in **RDS**, so tasks survive when pods are replaced.
Region: **eu-north-1 (Stockholm)**. Shell: **PowerShell** (Windows). Run every command yourself, in order.
Before you start: chapters 10 and 11 work for you (RDS `awsdp-taskflow`, cluster `awsdp-eks`, namespace `taskflow`, the `artifactory` pull secret).

## Words you'll need
| Word | Plain meaning |
|---|---|
| GitOps | Git is the single source of truth for what runs; a tool in the cluster makes the cluster match Git |
| Flux | that tool: controllers that run inside the cluster |
| GitRepository | Flux's object for "where is the repo, which branch, how to log in" |
| Kustomization (Flux) | Flux's object for "apply this folder of the repo, every minute, and fix any difference" |
| Drift | the cluster differs from Git (someone changed it by hand) |
| Deploy token | a read-only GitLab login for one project, made for machines |

## The files
```
k8s\apps\taskflow\deployment.yaml   chapter 11b's Deployment + the database settings from the Secret taskflow-db
k8s\apps\taskflow\service.yaml      the Service taskflow (port 80 -> 8080)
k8s\apps\taskflow\kustomization.yaml  the list of files Flux applies, in namespace taskflow
k8s\flux\taskflow.yaml              GitRepository (GitLab, main, every minute) + Kustomization (k8s/apps/taskflow, prune)
terraform\envs\lab\main.tf          the EKS nodes may now reach GitLab (8929, for Flux) and RDS (5432, for TaskFlow)
```
Secrets never go into Git: the deploy token and the database login are created with `kubectl`.

## 0. Every new PowerShell window
```powershell
cd D:\Projects\aws-devops-platform
$env:AWS_PROFILE = "awsdp"; $env:AWS_REGION = "eu-north-1"; $env:AWS_PAGER = ""
```

## 1. Let the cluster reach GitLab and the database
```powershell
cd terraform\envs\lab
terraform plan          # 2 to add (security group rules), 1 to change (node group back to 2 nodes)
terraform apply
terraform output -raw gitlab_git_url
terraform output -raw db_address
cd ..\..\..
kubectl get nodes       # 2 x Ready (after 2-3 minutes)
```

## 2. Install Flux
```powershell
kubectl apply -f https://github.com/fluxcd/flux2/releases/download/v2.9.4/install.yaml
kubectl -n flux-system get pods
```
Expected: the namespace `flux-system`, the Flux resource types (CRDs), and its controllers `Running`.

## 3. A read-only login for Flux (GitLab deploy token)
GitLab -> **taskflow** -> **Settings** -> **Repository** -> **Deploy tokens** -> **Add token**: name `flux`, scope `read_repository` -> **Create deploy token**.
Copy the username and the token (shown once).
```powershell
kubectl -n flux-system create secret generic gitlab-deploy-token --from-literal=username=<username> --from-literal=password=<token>
```

## 4. The database login for TaskFlow
```powershell
$db  = terraform -chdir=terraform/envs/lab output -raw db_address
$arn = aws rds describe-db-instances --db-instance-identifier awsdp-taskflow --query "DBInstances[0].MasterUserSecret.SecretArn" --output text
$s   = aws secretsmanager get-secret-value --secret-id $arn --query SecretString --output text | ConvertFrom-Json
kubectl -n taskflow create secret generic taskflow-db --from-literal=url="jdbc:postgresql://${db}:5432/taskflow" --from-literal=username=$($s.username) --from-literal=password=$($s.password)
Remove-Variable s
```

## 5. Hand TaskFlow over to Git
Remove what was made by hand in chapter 11b, put GitLab's address into `k8s\flux\taskflow.yaml` (the `url:` line), then merge the files to `main` through a merge request.
```powershell
kubectl delete -f k8s\ch11b
kubectl apply -f k8s\flux\taskflow.yaml
kubectl -n flux-system get gitrepository,kustomization
kubectl -n taskflow get pods
```
Expected: `GitRepository taskflow  READY True  stored artifact for revision 'main@sha1:...'`, `Kustomization taskflow  READY True  Applied revision: main@sha1:...`, two TaskFlow pods `1/1`.

## 6. Data that survives
```powershell
kubectl -n taskflow port-forward svc/taskflow 18080:80        # window 1, leave it running
Invoke-RestMethod -Method Post -Uri http://localhost:18080/api/tasks -ContentType "application/json" -Body '{"title":"Kept in RDS"}'   # window 2
kubectl -n taskflow delete pod -l app=taskflow
Invoke-RestMethod http://localhost:18080/api/tasks                # restart the port-forward first
```
Expected: the task is still there after both pods were replaced (chapter 11b lost it: H2 in memory).

## 7. Drift: change the cluster by hand
```powershell
kubectl -n taskflow scale deployment taskflow --replicas=5
kubectl -n taskflow get pods
kubectl -n taskflow get pods -w      # within a minute: back to 2
```

## 8. Deploy by merge request
Change `image:` in `k8s\apps\taskflow\deployment.yaml` to the tag of the newest main pipeline, merge it, and watch:
```powershell
kubectl -n flux-system get kustomization taskflow -w
kubectl -n taskflow get pods -w
kubectl -n taskflow get deployment taskflow -o wide
```

## Pitfalls
- **GitRepository `authentication required`**: the deploy token secret is missing or in the wrong namespace (`flux-system`).
- **GitRepository `timeout` / `connection refused`**: the nodes may not reach GitLab: step 1 (security group rule on 8929).
- **Pods `CrashLoopBackOff` with `Connection to ... 5432 refused` or timeout**: step 1 (RDS rule) or the database is stopped.
- **Scaling by hand "doesn't stick"**: by design. Change replicas in Git.
