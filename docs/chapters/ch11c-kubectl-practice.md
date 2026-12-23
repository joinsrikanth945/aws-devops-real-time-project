# Chapter 11c: kubectl practice

Goal: meet the errors you will really see in a cluster, on purpose, and learn to read them: **InvalidImageName**, **OOMKilled**,
**CrashLoopBackOff**, a pod that runs but is **never ready**, an **orphan** pod, a **ConfigMap** change that does nothing (yet),
and **Jobs / CronJobs**. Plus the two habits that save the most time: generate YAML instead of typing it, and a fixed order for troubleshooting.
Region: **eu-north-1 (Stockholm)**. Cost: the cluster from chapter 11 (about $0.30 an hour on top of chapter 10). Scale to 0 or destroy at the end.
Shell: **PowerShell** (Windows). Run every command yourself, in order. Everything happens in its own namespace, `practice`.
Before you start: chapter 11 works for you (cluster `awsdp-eks`).

## Words you'll need
| Word | Plain meaning |
|---|---|
| Dry run | `--dry-run=client -o yaml`: kubectl writes the YAML for you instead of creating anything |
| InvalidImageName | the image name itself is malformed (e.g. `nginx:1:27`), so nothing can be pulled |
| OOMKilled / 137 | the container used more memory than its limit; the kernel killed it (exit code 137) |
| CrashLoopBackOff | the container keeps dying; Kubernetes restarts it, waiting longer each time |
| Readiness | "may this pod get traffic?" A pod can be Running but not Ready (0/1) |
| Label / selector | name tags on pods / the rule a Deployment or Service uses to find "its" pods |
| ConfigMap | settings stored outside the image, e.g. as environment variables |
| Job / CronJob | a task that runs once and finishes / a Job started on a timetable (in UTC) |

## The files
```
k8s\ch11c\web.yaml          exercise 1: generated with --dry-run (3 x nginx)
k8s\ch11c\memory-hog.yaml   exercise 2: busybox eating memory, limit 64Mi
k8s\ch11c\picky.yaml        exercise 3: nginx with a readiness check on /healthz (a page nginx doesn't have) + a Service
k8s\ch11c\greeter.yaml      exercise 5: ConfigMap greeter-config (GREETING, TEAM) + a Deployment that prints them
k8s\ch11c\job.yaml          exercise 6: Job countdown (generated)
k8s\ch11c\cronjob.yaml      exercise 6: CronJob ticker, every minute (generated)
```

## 0. Every new PowerShell window, and the practice area
```powershell
cd D:\Projects\aws-devops-platform
$env:AWS_PROFILE = "awsdp"; $env:AWS_REGION = "eu-north-1"
kubectl create namespace practice          # once
```

## 1. Generate YAML, and InvalidImageName
```powershell
kubectl -n practice create deployment web --image=nginx:1:27-alpine --replicas=3 --dry-run=client -o yaml | Set-Content -Encoding ascii k8s/ch11c/web.yaml
Get-Content k8s/ch11c/web.yaml              # read it before you apply it
kubectl apply -f k8s/ch11c/web.yaml
kubectl -n practice get deployment,pods -o wide
```
Expected: all three pods `0/1 InvalidImageName`: the typo `nginx:1:27` (a colon instead of a dot). Fix it **in the file**, then apply again:
```powershell
(Get-Content k8s/ch11c/web.yaml) -replace 'nginx:1:27', 'nginx:1.27' | Set-Content -Encoding ascii k8s/ch11c/web.yaml
Select-String -Path k8s/ch11c/web.yaml -Pattern image
kubectl apply -f k8s/ch11c/web.yaml
kubectl -n practice get pods -w
```
Expected: changing the file alone does nothing; after `apply`, three new pods `1/1 Running`.

## 2. OOMKilled and CrashLoopBackOff
```powershell
kubectl apply -f k8s/ch11c/memory-hog.yaml
kubectl -n practice get pods -l app=hog -w
kubectl -n practice describe pod -l app=hog | Select-String -Pattern "State|Reason|Exit Code|Restart Count|Limits|memory"
kubectl -n practice logs -l app=hog --previous
```
Expected: `OOMKilled`, `Exit Code: 137`, `Limits: memory: 64Mi`, the restart count growing, then `CrashLoopBackOff` (longer waits between restarts).

## 3. Running, but never ready
```powershell
kubectl apply -f k8s/ch11c/picky.yaml
kubectl -n practice get pods -l app=picky
kubectl -n practice get endpointslices -l kubernetes.io/service-name=picky
kubectl -n practice describe pod -l app=picky | Select-String -Pattern "Readiness|Unhealthy"
```
Expected: `0/1 Running`; the readiness check asks for `/healthz`, nginx answers 404. Fix the path, apply:
```powershell
(Get-Content k8s/ch11c/picky.yaml) -replace 'path: /healthz', 'path: /' | Set-Content -Encoding ascii k8s/ch11c/picky.yaml
kubectl apply -f k8s/ch11c/picky.yaml
kubectl -n practice get pods -l app=picky
```
Expected: two new pods `1/1`; only now does the Service send them traffic.

## 4. Labels, and an orphan
```powershell
kubectl -n practice get pods -l app=web --show-labels
$p = kubectl -n practice get pods -l app=web -o jsonpath="{.items[0].metadata.name}"
kubectl -n practice label pod $p app-
kubectl -n practice get pods --show-labels
kubectl -n practice get deployment web
kubectl -n practice delete pod $p
```
Expected: the Deployment counts its pods by label. Without `app=web` it sees only 2, starts a new one at once (`3/3` again), and the old pod
keeps running as an **orphan** nobody looks after. Useful for debugging; delete it afterwards.

## 5. A ConfigMap change that does nothing (yet)
```powershell
kubectl apply -f k8s/ch11c/greeter.yaml
kubectl -n practice logs deployment/greeter --tail=3
kubectl -n practice create configmap greeter-config --from-literal=GREETING=Namaste --from-literal=TEAM="SreeKode Labs" --dry-run=client -o yaml | kubectl apply -f -
kubectl -n practice logs deployment/greeter --tail=3
kubectl -n practice rollout restart deployment greeter
kubectl -n practice logs deployment/greeter --tail=3
```
Expected: `Hello from SreeKode Labs`; after the ConfigMap change **still Hello** (environment variables are read when the container starts);
after the restart: `Namaste from SreeKode Labs`.

## 6. A Job and a CronJob
```powershell
kubectl -n practice create job countdown --image=busybox:1.37 --dry-run=client -o yaml -- sh -c 'for i in 5 4 3 2 1; do echo $i; sleep 1; done; echo liftoff' | Set-Content -Encoding ascii k8s/ch11c/job.yaml
kubectl apply -f k8s/ch11c/job.yaml
kubectl -n practice get job countdown
kubectl -n practice logs job/countdown
kubectl -n practice create cronjob ticker --image=busybox:1.37 --schedule="*/1 * * * *" --dry-run=client -o yaml -- sh -c 'date; echo tick' | Set-Content -Encoding ascii k8s/ch11c/cronjob.yaml
kubectl apply -f k8s/ch11c/cronjob.yaml
kubectl -n practice get cronjob,jobs
```
Expected: `countdown  Complete  1/1`, logs `5 4 3 2 1 liftoff`. The CronJob starts a new Job every minute; its `date` shows **UTC**, not your local time.

## 7. The manual, and clean up
```powershell
kubectl explain cronjob.spec
kubectl explain cronjob.spec.jobTemplate --recursive | Select-Object -First 20
kubectl get all -n practice
kubectl delete namespace practice
```
Expected: `explain` documents every field. Deleting the namespace deletes everything inside it.

## When a pod misbehaves: the order
```powershell
kubectl -n <ns> get pods
kubectl -n <ns> describe pod <name>        # Events, Reason, Exit Code, Restart Count
kubectl -n <ns> logs <name>
kubectl -n <ns> logs <name> --previous     # the container that died
kubectl -n <ns> get events --sort-by=.lastTimestamp
```
Exit code **137**: killed (often out of memory). **1**: the app itself failed.

## Pitfalls we hit
- **`Get-Content .\k8s\ch11b\web.yaml`: path not found**: wrong folder (ch11b instead of ch11c). Check the path you wrote to.
- **`Set-Content` without `-Encoding ascii`** in Windows PowerShell 5.1 can write UTF-16; kubectl then can't read the file.
- **Editing the file does nothing** until you `kubectl apply` it again.
- **`logs` after a ConfigMap change still shows the old value**: restart the Deployment.
- **The CronJob ran "an hour early"**: CronJob schedules are UTC by default.
