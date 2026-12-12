// netctl web UI: one Alpine component over the controller's /api (see HANDOVER.md §11).
// Open /?mock to use the saved responses in client/mock/ instead of live routers.
const MOCK = location.search.includes("mock");
const MOCK_FILES = { status: "status", jobs: "jobs", "jobs/1": "job-optimize" };
const sleep = ms => new Promise(r => setTimeout(r, ms));
const esc = s => String(s).replace(/[&<>"]/g, c => `&#${c.charCodeAt(0)};`);

document.addEventListener("alpine:init", () => Alpine.data("netctl", () => ({
  status: null, invites: [], jobs: [], job: null, site: null, error: "",
  token: localStorage.token || "",
  get s() { return this.status?.sites[this.site]; },   // the selected site

  async api(method, path, body) {
    if (MOCK) {
      if (method !== "GET") return { id: 1 };
      if (path === "invites") return { invites: ["INVITE-DEMO"] };
      return (await fetch(`mock/${MOCK_FILES[path]}.json`)).json();
    }
    const r = await fetch(`/api/${path}`, {
      method, body: body && JSON.stringify(body),
      headers: { "Content-Type": "application/json", Authorization: `Bearer ${this.token}` },
    });
    const data = await r.json();
    if (!r.ok) throw new Error(data.error || r.status);
    return data;
  },

  async load() {
    try {
      [this.status, { invites: this.invites }, { jobs: this.jobs }] = await Promise.all(
        ["status", "invites", "jobs"].map(p => this.api("GET", p)));
      this.error = "";
    } catch (e) { this.error = e.message; }
  },

  init() { this.load(); setInterval(() => this.load(), 5000); },

  async run(method, path, body) {   // POST/DELETE; follows the job it starts, if any
    try {
      const r = await this.api(method, path, body);
      while (r.id) {
        this.job = await this.api("GET", `jobs/${r.id}`);
        if (["done", "failed"].includes(this.job.state)) break;
        await sleep(1000);
      }
      this.load();
    } catch (e) { this.error = e.message; }
  },

  ago: s => s == null ? "never" : `${Math.round(s)} s ago`,
  up: peer => peer && peer.handshake_s != null && peer.handshake_s < 180,
  provisionCmd: t => `python3 provision.py --password ROUTER_PASS --token ${t} --name NEW-NAME`,

  // topology: relays on top, sites below, tunnels as lines, site pairs as arcs under the sites
  svg() {
    if (!this.status) return "";
    const relays = Object.keys(this.status.relays), sites = Object.keys(this.status.sites);
    const x = (i, n) => 800 * (i + 1) / (n + 1), Y1 = 50, Y2 = 200;
    const sx = Object.fromEntries(sites.map((s, i) => [s, x(i, sites.length)]));
    let out = "";
    // tunnel lines: up / down, or unknown when the site itself can't be reached (no data)
    sites.forEach(s => relays.forEach((r, i) => {
      const st = this.status.sites[s];
      const cls = !st.reachable ? "t-unknown" : this.up(st.relays?.[r]) ? "t-up" : "t-down";
      out += `<line x1="${sx[s]}" y1="${Y2}" x2="${x(i, relays.length)}" y2="${Y1}" class="${cls}"/>`;
    }));
    // pair arcs: the path one side reports (the other side may be unreachable)
    this.status.pairs.forEach(p => {
      const a = sx[p.a], b = sx[p.b], d = 40 + Math.abs(b - a) / 4, path = p.a_to_b ?? p.b_to_a;
      const cls = path === "direct" ? "p-direct" : path ? "p-relay" : "p-unknown";
      out += `<path d="M${a},${Y2} Q${(a + b) / 2},${Y2 + 2 * d} ${b},${Y2}" class="pair ${cls}"/>
        <text class="label" x="${(a + b) / 2}" y="${Y2 + d + 4}">${esc(path ?? "unknown")}</text>`;
    });
    // only sites are clickable; relays have no detail panel
    const node = (name, cx, cy, ok, cls) => `<g class="node ${cls} ${ok ? "" : "off"} ${name === this.site ? "sel" : ""}"
      ${cls === "site" ? `data-site="${esc(name)}"` : ""}><circle cx="${cx}" cy="${cy}" r="24"/>
      <text x="${cx}" y="${cy + 4}">${esc(name)}</text></g>`;
    relays.forEach((r, i) => out += node(r, x(i, relays.length), Y1, this.status.relays[r].reachable, "relay"));
    sites.forEach(s => out += node(s, sx[s], Y2, this.status.sites[s].reachable, "site"));
    return `<svg viewBox="0 0 800 360">${out}</svg>`;
  },
})));
