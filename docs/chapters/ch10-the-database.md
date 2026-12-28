# Chapter 10: The database

Goal: TaskFlow gets a real database, **PostgreSQL 17 on Amazon RDS**, and its tables are changed only by **Flyway** migrations that
the pipeline runs, with the database login coming from **Vault**. Nobody types `CREATE TABLE` by hand.
Region: **eu-north-1 (Stockholm)**. Cost: about **$0.47 an hour** (chapter 9's servers + NAT, plus RDS db.t4g.micro about 2 cents).
Shell: **PowerShell** (Windows). Run every command yourself, in order.
Before you start: chapter 9 works for you (GitLab, runner, Artifactory + Vault, SonarQube), and **Docker Desktop** is running.

## Words you'll need
| Word | Plain meaning |
|---|---|
| RDS | Amazon's managed database service: AWS runs the server, patches it and takes backups |
| Migration | one numbered SQL file that changes the schema, e.g. `V2__add_task_priority.sql` |
| Flyway | the tool that runs the migrations in order and remembers which ones are done (like Git, for the database) |
| `flyway_schema_history` | Flyway's own table: one row per applied migration, with a checksum |
| Checksum | a fingerprint of a file: if an applied migration is edited later, the fingerprint no longer matches |
| Port forwarding | a tunnel from a port on your PC to a server inside the VPC, here through SSM |

## The files
```
terraform\modules\database\        subnet group, security group (5432 from the runner only), aws_db_instance: PostgreSQL 17,
                                   db.t4g.micro, 20 GB gp3 encrypted, manage_master_user_password (RDS keeps it in Secrets Manager)
terraform\envs\lab\                module "database" (switch enable_database), outputs db_address and db_tunnel_command
ansible\roles\tools\               reads the database and its login from RDS / Secrets Manager and stores it in Vault:
                                   secret/taskflow/database (url, username, password); policy taskflow-ci may read it
app\pom.xml                        spring-boot-starter-flyway, flyway-database-postgresql, postgresql driver, H2 for the tests;
                                   tomcat.version 11.0.29 (CVE fix, see the pitfalls)
app\src\main\resources\db\migration\
    V1__create_tasks.sql           the tasks table
    V2__add_task_priority.sql      new column priority, default MEDIUM
app\src\main\resources\application.yml   flyway enabled, ddl-auto: validate (Hibernate checks, Flyway changes)
.gitlab-ci.yml                     stage migrate: job migrate (flyway/flyway:11-alpine, main only, login from Vault);
                                   container-image now needs migrate too
```

## 0. Before you start
One-time setup from chapter 8 done (`AWS_PROFILE`, region, `.env`). Open PowerShell in `D:\Projects\aws-devops-platform`,
sign in if needed (`aws login --profile awsdp`). Playbooks run with `docker compose run --rm ansible <playbook>.yml`.

## 1. Everything from chapter 9 back
Destroyed: chapter 9 steps 1 to 3 (apply, GitLab + restore + runner, `tools.yml`, `quality.yml`, `tools.yml` again).

## 2. The database
Add `enable_database = true` to `terraform.tfvars` (it needs `enable_runner = true`: only the runner may reach the database).
```powershell
cd terraform\envs\lab
terraform init           # new module block
terraform plan
terraform apply          # type yes
cd ..\..\..
```
RDS takes about 5 to 8 minutes. Check it in the AWS console -> RDS -> Databases -> `awsdp-taskflow`:
Status `Available`, engine PostgreSQL 17, class db.t4g.micro.

## 3. The login into Vault
Run `docker compose run --rm ansible tools.yml`. The new tasks find the database, read the login RDS keeps in Secrets Manager and write it to Vault:
"The secret - database login" shows `changed`. Nobody ever sees the password.

## 4. Look at the empty database (optional, but good to see)
The database lets in only the runner, so we tunnel through it. Use **local port 15432** if Postgres already runs on your PC (5432 is taken).
Second window, from the lab folder: `terraform output -raw db_tunnel_command`, copy it, change `localPortNumber=5432` to `15432`, run it.
The password: AWS console -> Secrets Manager -> the secret starting with `rds!db-` -> Retrieve secret value -> copy `password`.
First window:
```powershell
docker run --rm -it postgres:17-alpine psql "host=host.docker.internal port=15432 dbname=taskflow user=taskflow_admin sslmode=require"
```
Paste the password when psql asks for it.
`\dt` shows `Did not find any relations`: an empty database. `\q` to leave.

## 5. The pipeline migrates
```powershell
git add .
git commit -m "Chapter 10: PostgreSQL on RDS, Flyway migrations, migrate stage with the DB login from Vault"
git push gitlab main
```
Five stages: build -> test -> quality -> **migrate** -> image. Our first run was red, but not because of the database: Trivy found a
new CRITICAL CVE in Tomcat (see the pitfalls). After the fix, the migrate job logs `Successfully applied 1 migration to schema "public", now at version v1`.
In psql: `\dt` shows `tasks` and `flyway_schema_history`.

## 6. A schema change: V2
On a branch, add `V2__add_task_priority.sql` (`ALTER TABLE tasks ADD COLUMN priority VARCHAR(10) DEFAULT 'MEDIUM' NOT NULL;`)
and the `priority` field in `Task.java` and `TaskResponse.java`, push, open a merge request, merge. Main's migrate job:
`Migrating schema "public" to version "2 - add task priority"`. Existing rows get `MEDIUM`.

## 7. Break it on purpose: edit an applied migration
Change `VARCHAR(120)` to `VARCHAR(200)` in **V1** (already applied) and push to main. Expected: migrate is red with
`Migration checksum mismatch for migration version 1`, and the image job doesn't run. The rule: **never edit an applied migration,
add a new one**. Undo it with Git:
```powershell
git revert --no-edit HEAD
git push gitlab main
```
`git revert` adds a new commit that undoes the edit (history stays complete). Main is green again; Flyway says the schema is up to date.
(`flyway repair` would make Flyway accept the edited file; that's for real emergencies, not for hiding a mistake.)

## 8. Backup, push, destroy
Close the tunnel, Run `docker compose run --rm ansible gitlab-backup.yml`, `git push origin main`, then in `terraform\envs\lab`: `terraform destroy` and the checks
from chapter 6. The database is deleted too (`skip_final_snapshot`, lab only). Next time Flyway simply applies V1 and V2 again on the new database.

## Pitfalls we hit
- **`psql: server does not support SSL`**: we weren't talking to RDS at all, but to another PostgreSQL already running on the PC
  on port 5432. Tunnel to local port **15432** instead.
- **Pasting the password into psql**: Ctrl+V works; nothing is shown while you paste, then press Enter.
- **The tunnel closed after about 20 minutes idle**: SSM ends idle sessions. Just start it again.
- **New CRITICAL CVE-2026-118028 in tomcat-embed-core 11.0.27** (published after chapter 9): until Spring Boot ships the fix,
  override the version in `pom.xml`: `<tomcat.version>11.0.29</tomcat.version>`. Remove the override when Spring Boot catches up.
- **`ddl-auto: update` is dangerous**: Hibernate would change tables on its own. We use `validate`: Hibernate only checks, Flyway changes.
- **Edited V1 -> `checksum mismatch`**: by design. Add a new migration (V3) instead; undo the edit with `git revert`.
