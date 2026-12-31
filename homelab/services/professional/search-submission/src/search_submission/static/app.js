// Comfort on top of plain forms: tick without a reload, undo, copy, theme. If a request fails,
// the list is loaded again, so it never shows something that was not saved.
"use strict";

const main = document.getElementById("main");
const toast = document.getElementById("toast");
const REFRESH_AFTER_MS = 60_000;
let toastTimer;
let loadedAt = Date.now();

// --- message

function say(text, { kind = "ok", action } = {}) {
  clearTimeout(toastTimer);
  const box = document.createElement("div");
  box.dataset.kind = kind;
  box.append(
    Object.assign(document.createElement("span"), { textContent: text }),
  );
  if (action) {
    const button = Object.assign(document.createElement("button"), {
      type: "button",
      textContent: action.label,
    });
    button.addEventListener("click", action.run, { once: true });
    box.append(button);
  }
  toast.replaceChildren(box);
  hideToastLater(action ? 8000 : 4000);
}

function hideToastLater(delay) {
  toastTimer = setTimeout(() => {
    // Not while someone is about to use it.
    if (toast.matches(":hover, :focus-within")) hideToastLater(2000);
    else toast.replaceChildren();
  }, delay);
}

// --- list

async function refresh() {
  const response = await fetch("/", { headers: { Accept: "text/html" } });
  if (!response.ok) throw new Error(`HTTP ${response.status}`);
  const next = new DOMParser().parseFromString(
    await response.text(),
    "text/html",
  );
  const wasOpen = document.getElementById("ticked")?.open;
  document.title = next.title;
  document
    .querySelector(".top > div")
    .replaceWith(next.querySelector(".top > div"));
  main.replaceChildren(...next.getElementById("main").childNodes);
  const ticked = document.getElementById("ticked");
  if (ticked && wasOpen) ticked.open = true;
  loadedAt = Date.now();
  markActive();
}

async function send(action, fields) {
  const response = await fetch(`/${action}`, {
    method: "POST",
    headers: { Accept: "application/json" },
    body: new URLSearchParams(fields),
  });
  if (!response.ok && response.status !== 409)
    throw new Error(`HTTP ${response.status}`);
  return (await response.json()).result;
}

async function submit(action, fields) {
  try {
    const result = await send(action, fields);
    await refresh();
    if (result === "changed") {
      say(
        "The entry has changed in the meantime. The list shows its current state.",
        {
          kind: "warn",
        },
      );
    } else if (result === "done") {
      say("Marked as done", {
        action: { label: "Undo", run: () => submit("undo", fields) },
      });
    } else {
      say("Reopened");
    }
    return true;
  } catch {
    say("No connection. Please reload the list.", {
      kind: "warn",
      action: { label: "Reload", run: () => location.reload() },
    });
    return false;
  }
}

main.addEventListener("submit", async (event) => {
  const form = event.target.closest("form[data-action]");
  if (!form) return;
  event.preventDefault();
  const button = form.querySelector("button");
  if (button.disabled) return;
  const row = form.closest(".row");
  const rows = [...row.parentElement.children];
  const position = rows.indexOf(row);
  const section = row.closest("[data-engine]")?.id;

  button.disabled = true;
  row.classList.add("leaving");
  const saved = await submit(
    form.dataset.action,
    Object.fromEntries(new FormData(form)),
  );
  if (!saved) {
    button.disabled = false;
    row.classList.remove("leaving");
    return;
  }
  // The list was replaced: continue with the entry that moved up, also for the keyboard.
  const left = section ? document.querySelectorAll(`#${section} .row`) : [];
  const next = left[Math.min(position, left.length - 1)];
  next?.querySelector(".button")?.focus({ preventScroll: true });
});

// --- copy and open

function markActive() {
  const url = sessionStorage.getItem("active");
  for (const row of document.querySelectorAll("#brave .row")) {
    row.classList.toggle("active", row.dataset.url === url);
  }
}

// Synchronous on purpose, although deprecated: the click also opens a new tab, and the modern
// clipboard API refuses to work as soon as this page has lost the focus to it.
function copy(text) {
  const field = Object.assign(document.createElement("textarea"), {
    value: text,
    readOnly: true,
    className: "sr",
  });
  document.body.append(field);
  field.select();
  field.setSelectionRange(0, text.length);
  const copied = document.execCommand("copy");
  field.remove();
  return copied;
}

main.addEventListener("click", (event) => {
  const link = event.target.closest("a[data-copy]");
  if (!link) return;
  const url = link.dataset.copy;
  sessionStorage.setItem("active", url);
  markActive();
  if (copy(url)) say("URL copied");
  else
    say("Copying failed. Please copy the URL by hand.", {
      kind: "warn",
    });
  link.focus({ preventScroll: true });
});

// --- coming back from another tab

document.addEventListener("visibilitychange", () => {
  if (
    document.visibilityState === "visible" &&
    Date.now() - loadedAt > REFRESH_AFTER_MS
  ) {
    refresh().catch(() => {}); // the shown list stays usable, a tick reports the failure
  }
});

// --- theme

const themeButton = document.getElementById("theme");
themeButton.hidden = false;
themeButton.addEventListener("click", () => {
  const root = document.documentElement;
  const system = matchMedia("(prefers-color-scheme: dark)").matches
    ? "dark"
    : "light";
  const next = (root.dataset.theme ?? system) === "dark" ? "light" : "dark";
  // Back to the system's choice is no choice: it follows the system again.
  if (next === system) delete root.dataset.theme;
  else root.dataset.theme = next;
  try {
    if (next === system) localStorage.removeItem("theme");
    else localStorage.setItem("theme", next);
  } catch {
    // storage is blocked: the choice holds until the next load
  }
});

// --- after a load

if (toast.firstElementChild) {
  hideToastLater(5000);
  history.replaceState(null, "", "/");
}
markActive();
