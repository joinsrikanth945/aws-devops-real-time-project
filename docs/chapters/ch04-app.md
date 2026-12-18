# Chapter 4: The app

Goal: the application the whole platform exists to run: **TaskFlow**, a small task board.
Small on purpose: the series is about building, securing, deploying and operating it.
Cost: **$0**, everything runs on your computer. Needed: **Docker Desktop** (running). No local Java or Maven.
Shell: **PowerShell** (Windows). Run every command yourself, from `D:\Projects\aws-devops-platform` (your clone).

## The picture: a restaurant
| In the app | In the restaurant |
|---|---|
| API (Spring Boot) | the kitchen: does the work, stores the orders |
| Website (HTML/JS) | the dining room and menu |
| nginx | the waiter: takes `/api/...` orders to the kitchen |
| Tests | the chef tastes the dish before it leaves |
| Docker image / container | a sealed lunchbox / the lunchbox opened and running |
| Health check | the "Open" sign |
| Metrics | the counter of orders and how fast they were served |

## Words you'll need
| Word | Plain meaning |
|---|---|
| API / endpoint | web addresses a program calls, e.g. `POST /api/tasks` = create a task |
| JSON | the text format the API speaks: `{"title":"Build the VPC"}` |
| Unit test / integration test | one piece in isolation / the whole app called like a real user |
| Multi-stage build | a big stage with build tools makes the app; a small stage only runs it |
| Docker Compose | starts several containers together from one file |
| Actuator | Spring Boot's built-in health and metrics endpoints |
| H2 | an in-memory database: fine for the lab, empty after a restart |

## The files
```
app\pom.xml                      Maven's list: Spring Boot 4.0, Java 21, libraries
app\Dockerfile                   2 stages: build + test (Maven/JDK) -> run (JRE, non-root user, health check)
app\src\main\java\...\task\      Task (what a task is), TaskController (endpoints), TaskService (rules), TaskRepository (database)
app\src\main\resources\application.yml   port 8080, H2, health + metrics on
app\src\test\java\...\task\      TaskServiceTest (5 unit tests), TaskApiTest (6 integration tests)
frontend\                        the board: index.html, app.js, styles.css
local-lab\docker-compose.yml     "api" (built from app\) + "web" (nginx serving frontend\)
local-lab\nginx.conf             /api/... -> the API container, everything else -> the website
```
A click travels: browser `:8081` -> nginx -> `/api/tasks` -> API container `:8080` -> TaskController -> TaskService -> H2 -> JSON back.

## 1. Look at the code
`Task.java` (`@Entity`, `enum Status { TODO, IN_PROGRESS, DONE }`, new tasks start as `TODO`), `TaskController.java`
(one `@...Mapping` per endpoint), `TaskRequest.java` (`@NotBlank` title), `TaskApiTest.java` (create, then read back, then check).

## 2. Build the image (tests run inside the build)
```powershell
docker version --format "{{.Server.Version}}"          # Docker Desktop running?
docker compose -f local-lab/docker-compose.yml --progress plain build api
```
First build: 5-10 minutes (downloads). Look for `Tests run: 11, Failures: 0, Errors: 0, Skipped: 0`, `BUILD SUCCESS`,
`Image taskflow-api:local Built`. **A failing test means no image.**
If every step says `CACHED`, nothing changed since the last build and the tests did not run again. To watch them run:
`docker compose -f local-lab/docker-compose.yml --progress plain build --no-cache api`

## 3. Start the lab
```powershell
docker compose -f local-lab/docker-compose.yml up -d
docker compose -f local-lab/docker-compose.yml ps                  # api: Up (healthy), web: Up
docker compose -f local-lab/docker-compose.yml logs --tail 15 api  # "Started TaskflowApplication"
```
**Port already allocated?** (`Bind for 0.0.0.0:8080 failed: port is already allocated`) Something else on your PC uses it.
Find it with `docker ps --format "table {{.Names}}\t{{.Ports}}"` or
`Get-NetTCPConnection -LocalPort 8080 -State Listen`. Don't stop your other app; pick another port for this window:
```powershell
$env:API_PORT = "8090"        # and/or $env:WEB_PORT = "8082"
docker compose -f local-lab/docker-compose.yml up -d
```
The commands below use 8090; use 8080 if you didn't change it.

## 4. The website
http://localhost:8081: add tasks, move them across the board, reload (they stay: they live in the API).

## 5. The API from PowerShell
```powershell
Invoke-RestMethod http://localhost:8090/api/tasks | Format-Table id, title, status
$body = @{ title = "Build the VPC"; description = "chapter 3" } | ConvertTo-Json
Invoke-RestMethod -Method Post -Uri http://localhost:8090/api/tasks -ContentType "application/json" -Body $body
Invoke-RestMethod "http://localhost:8090/api/tasks?status=DONE" | Format-Table id, title, status
# an empty title is rejected with 400; PowerShell 5.1 needs this to show the error body:
try { Invoke-RestMethod -Method Post -Uri http://localhost:8090/api/tasks -ContentType "application/json" -Body '{"title":""}' } catch { (New-Object IO.StreamReader($_.Exception.Response.GetResponseStream())).ReadToEnd() }
```
Expected error: `{"detail":"Request is not valid", ..., "status":400, "title":"Bad Request", "errors":["title: must not be blank"]}`

## 6. Health and metrics
```powershell
Invoke-RestMethod http://localhost:8090/actuator/health/liveness     # UP: alive (Kubernetes restarts it if not)
Invoke-RestMethod http://localhost:8090/actuator/health/readiness    # UP: ready for traffic
(Invoke-WebRequest http://localhost:8090/actuator/prometheus -UseBasicParsing).Content -split "`n" | Select-String 'http_server_requests_seconds_count.*/api/tasks'
```
One line per method + status with a count (GET 200, POST 201, POST 400, PUT 200).

## 7. Break a test on purpose
In `Task.java` change `Status.TODO` to `Status.DONE`, save, rebuild (`... build api`).
Expected: `Tests run: 11, Failures: 4` (e.g. `createThenReadATask ... expected:<TODO> but was:<DONE>`), `BUILD FAILURE`, no image.
The running containers are not affected. Undo the change and rebuild: `Failures: 0` again.
Careful: Java comments are `//` (not `#`). A `#` in Java gives a **compilation error** (`illegal character: '#'`) before the tests even run.

## 8. Look inside the image
```powershell
docker image ls --format "table {{.Repository}}:{{.Tag}}\t{{.Size}}" | Select-String "taskflow"
docker history taskflow-api:local --format "table {{.CreatedBy}}\t{{.Size}}" | Select-Object -First 9
docker compose -f local-lab/docker-compose.yml exec api id       # uid=10001(app): not root
```
Our own code is one small layer (about 127 kB); the Maven build image is not in the list (multi-stage: never shipped).

## 9. Stop
```powershell
docker compose -f local-lab/docker-compose.yml down
```
Containers and the lab network are removed; the image stays. H2 is in memory, so the tasks are gone (chapter 10: PostgreSQL).

## Tips
- Don't click inside a running PowerShell window: the title turns to "Select ..." and the program pauses. Press **Esc**.
- Warnings about Mockito / "a Java agent has been loaded dynamically" during the tests are notices, not failures.
