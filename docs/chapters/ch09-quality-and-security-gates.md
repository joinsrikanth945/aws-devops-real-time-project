# Chapter 9: Quality and security gates

Goal: nothing reaches Artifactory unless the code is clean (**SonarQube** quality gate), the libraries inside the jar have no
CRITICAL holes (**Trivy**, every pipeline, merge requests too) and neither has the finished image (**Trivy**, before the push).
Region: **eu-north-1 (Stockholm)**. Cost: about **$0.45 an hour** (GitLab + runner + tools + quality server + NAT). Destroy at the end.
Shell: **PowerShell** (Windows). Run every command yourself, in order.
Before you start: chapter 8 works for you (Artifactory, Vault, the `gitlab-ci` user), and **Docker Desktop** is running.

## Words you'll need
| Word | Plain meaning |
|---|---|
| Static analysis | checking code by reading it, without running it (SonarQube) |
| Quality gate | SonarQube's pass/fail rule: here coverage >= 50 %, duplication <= 5 %, plus SonarQube's own "new code" rules |
| Code coverage | how much of the code the tests actually run (measured by JaCoCo) |
| CVE | the public ID of a known security hole, e.g. CVE-2022-42889 |
| Severity | LOW, MEDIUM, HIGH, CRITICAL. Our pipeline stops on CRITICAL |
| Clean as you code | old code may be imperfect, everything new must be clean |

## The files
```
terraform\modules\tools-server\       now reusable: role tag, ports and SG description as variables (moved blocks keep chapter 8's rules)
terraform\envs\lab\                   module "quality_server": c7i-flex.large, 10.20.128.51, port 9000 from the runner only
ansible\quality.yml + roles\quality\  SonarQube Community 26.11 + PostgreSQL in Docker (named volumes); admin password, project,
                                      quality gate and a project analysis token via SonarQube's Web API; token into SSM
ansible\roles\tools\                  copies the SonarQube token from SSM into Vault (policy taskflow-ci reads both secrets)
app\pom.xml                           JaCoCo 0.8.14 (coverage report); Spring Boot 4.0.10
.gitlab-ci.yml                        stage quality: sonar (main) + trivy-deps (all); container-image scans the image before the push
```

## 0. Every new PowerShell window
As in chapter 8 (profile, region, `ANSIBLE_SSM_BUCKET`, `GITLAB_BACKUP_BUCKET`). Ansible:
```powershell
docker run --rm -v "${PWD}\ansible:/ansible" -v "$env:USERPROFILE\.aws:/root/.aws" -w /ansible -e AWS_PROFILE -e AWS_REGION -e ANSIBLE_SSM_BUCKET -e GITLAB_BACKUP_BUCKET awsdp-ansible ansible-playbook <playbook>.yml
```

## 1. Everything from chapter 8 back
Servers stopped: `aws ec2 start-instances`, wait 3 minutes, run `tools.yml` (Vault starts sealed).
Destroyed: chapter 8 steps 1 to 4 (apply, GitLab + restore + runner, `tools.yml`, the Artifactory user and permission by hand).

## 2. The quality server
Add `enable_quality = true` to `terraform.tfvars`.
```powershell
terraform -chdir=terraform/envs/lab init "-backend-config=backend.hcl"     # a new module block needs init once
terraform -chdir=terraform/envs/lab plan "-out=tfplan"
terraform -chdir=terraform/envs/lab apply "tfplan"
```
Expected: `Plan: 7 to add, 0 to change, 0 to destroy`, and `artifactory[0] has moved to this["8082-0"]`, `vault[0] has moved to
this["8200-0"]` (same rules, new names). Wait until four servers are `Online` (`aws ssm describe-instance-information`).

## 3. SonarQube
Run `quality.yml` (first time about 8 minutes). Expected: `TaskFlow fails when: [new_coverage LT 80, new_duplicated_lines_density GT 3,
new_security_hotspots_reviewed LT 100, new_violations GT 0, coverage LT 50, duplicated_lines_density GT 5]` and
`Token 'gitlab-ci' for taskflow: new, stored in SSM`. Then run `tools.yml` once: "The secret - SonarQube token" shows `ok`.

## 4. The pipeline
```powershell
git add .
git commit -m "Chapter 9: quality server (SonarQube), quality gate and Trivy scans in the pipeline"
git push gitlab main
```
Four stages: build -> test -> quality (`sonar`, `trivy-deps`) -> image. Our first runs were red, twice (see the pitfalls):
Trivy found CRITICAL CVEs in Spring Boot 4.0.1's libraries. The fix, as a merge request:
```powershell
git switch -c spring-boot-4.0.10
# app/pom.xml: spring-boot-starter-parent 4.0.1 -> 4.0.10
git commit -am "Spring Boot 4.0.1 -> 4.0.10: fixes CRITICAL CVEs found by Trivy"
git push gitlab spring-boot-4.0.10
```
Create the merge request, click **Set to auto-merge**. Main then runs green: SonarQube "Passed" (97.3 % coverage, 0 issues,
0 % duplication), the image scan reports some HIGH findings in BusyBox and 0 CRITICAL, and the image is pushed.
Look at SonarQube: `sonarqube_tunnel_command`, `http://localhost:9000`, user `admin`, password from SSM:
```powershell
aws ssm get-parameter --name /quality/awsdp/sonar-admin-password --with-decryption --query Parameter.Value --output text | Set-Clipboard
```

## 5. Break it on purpose: Text4Shell
```powershell
git switch -c try-text4shell
# app/pom.xml: add org.apache.commons:commons-text 1.9
git commit -am "Demo: add commons-text 1.9 (Text4Shell) - must be blocked"
git push gitlab try-text4shell
```
Create the merge request. Expected: compile and tests green, `trivy-deps` red with `commons-text ... CVE-2022-42889 CRITICAL 1.9 -> 1.10.0`,
"Merge blocked: pipeline must succeed". Close the merge request, then:
```powershell
git switch main
git branch -D try-text4shell
git push gitlab --delete try-text4shell
```

## 6. Backup, push, destroy
Close the tunnels, run `gitlab-backup.yml`, `git push origin main`, then `terraform -chdir=terraform/envs/lab destroy`
(51 resources) and the checks from chapter 6 (no servers, no NAT gateway, no loose disks).
Next time, `quality.yml` sees that SonarQube is new: it creates a new token and replaces it in SSM; run `tools.yml` after it.

## Pitfalls we hit
- **`Module not installed`** after adding `module "quality_server"`: every new module block needs `terraform init` once.
- **`trivy fs` on pom.xml -> `429 Too Many Requests`** from Maven Central (Retry-After 1800 s): Trivy resolves every library of the
  pom remotely. Scan the jar the tests built instead (`trivy rootfs app/target/`): no internet, and it's what we really ship.
- **The image job ran although the scan failed**: `needs:` lists exactly what a job waits for, it ignores the rest of the earlier stages.
  `container-image` needs `[tests, sonar, trivy-deps]`.
- **Real CRITICAL CVEs in Spring Boot 4.0.1** (spring-boot, spring-webmvc RCE, Tomcat): pinned versions must also be updated on purpose.
  The 4.0 line gets free fixes until 31 Dec 2026; then move to 4.1 or newer.
- **SonarQube's gate has 6 conditions, not 2**: creating a gate adds SonarQube's "new code" conditions. They count from the second analysis.
- **Community Build analyses main only**: no merge request analysis (paid editions). Trivy guards the merge requests.
- **Trivy is pinned (0.76.2)**: in March 2026 a hijacked Trivy release (0.69.4) stole secrets from CI pipelines that used `latest`.
- **Maven Central blocks the NAT address for 30 minutes after a 429**: Maven jobs with a cache hit keep working; a changed pom.xml needs downloads.
