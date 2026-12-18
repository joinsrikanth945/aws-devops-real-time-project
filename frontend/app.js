// TaskFlow frontend: plain JavaScript, no build step. Talks to the API at /api (same origin).
const API = "/api/tasks";
const NEXT = { TODO: "IN_PROGRESS", IN_PROGRESS: "DONE", DONE: "TODO" };
const NEXT_LABEL = { TODO: "Start", IN_PROGRESS: "Finish", DONE: "Reopen" };

async function request(path, options = {}) {
  const res = await fetch(path, { headers: { "Content-Type": "application/json" }, ...options });
  if (!res.ok && res.status !== 204) {
    const problem = await res.json().catch(() => ({}));
    throw new Error(problem.detail || `HTTP ${res.status}`);
  }
  return res.status === 204 ? null : res.json();
}

function taskItem(task) {
  const li = document.createElement("li");
  const title = document.createElement("strong");
  title.textContent = task.title;
  li.appendChild(title);
  if (task.description) {
    const p = document.createElement("p");
    p.textContent = task.description;
    li.appendChild(p);
  }
  const move = document.createElement("button");
  move.textContent = NEXT_LABEL[task.status];
  move.onclick = () => save(task.id, { title: task.title, description: task.description, status: NEXT[task.status] });
  const del = document.createElement("button");
  del.textContent = "Delete";
  del.className = "danger";
  del.onclick = () => remove(task.id);
  li.append(move, del);
  return li;
}

async function render() {
  const tasks = await request(API);
  document.querySelectorAll(".column").forEach((col) => {
    const ul = col.querySelector("ul");
    ul.replaceChildren(...tasks.filter((t) => t.status === col.dataset.status).map(taskItem));
  });
}

async function save(id, body) {
  await request(`${API}/${id}`, { method: "PUT", body: JSON.stringify(body) });
  render();
}

async function remove(id) {
  await request(`${API}/${id}`, { method: "DELETE" });
  render();
}

document.getElementById("new-task").addEventListener("submit", async (e) => {
  e.preventDefault();
  const title = document.getElementById("title");
  const description = document.getElementById("description");
  await request(API, { method: "POST", body: JSON.stringify({ title: title.value, description: description.value }) });
  e.target.reset();
  title.focus();
  render();
});

async function checkApi() {
  const el = document.getElementById("api-status");
  try {
    const health = await request("/actuator/health/readiness");
    el.textContent = `API: ${health.status}`;
    el.className = "status up";
    render();
  } catch (err) {
    el.textContent = `API not reachable (${err.message})`;
    el.className = "status down";
  }
}

checkApi();
