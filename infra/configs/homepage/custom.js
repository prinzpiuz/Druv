// Make LAN links follow the address Homepage was opened on.
//
// services.yaml links use http://{{HOMEPAGE_VAR_HOMELAB_IP}}:<port>, the LAN IP.
// When Homepage is opened on another homelab address (the Tailscale name
// "druv", a *.ts.net name or a Tailscale 100.x IP), this script points those
// links at that address instead, keeping the port and path.
//
// It changes only links in the browser. ping: and widget url: entries run on
// the server and keep the LAN IP. Links to public domains are never changed,
// and nothing changes when Homepage is opened on a public domain.
(() => {
  const here = window.location.hostname;
  const ipv4 = /^(\d{1,3})\.(\d{1,3})\.\d{1,3}\.\d{1,3}$/;

  // 10/8, 172.16/12, 192.168/16
  const isPrivateIPv4 = (host) => {
    const m = host.match(ipv4);
    if (!m) return false;
    const [a, b] = [Number(m[1]), Number(m[2])];
    return a === 10 || (a === 172 && b >= 16 && b <= 31) || (a === 192 && b === 168);
  };
  // Tailscale addresses: 100.64.0.0/10
  const isTailscaleIPv4 = (host) => {
    const m = host.match(ipv4);
    return Boolean(m) && Number(m[1]) === 100 && Number(m[2]) >= 64 && Number(m[2]) <= 127;
  };
  // Short names (MagicDNS "druv") and full MagicDNS names
  const isLocalName = (host) => !host.includes(".") || host.endsWith(".ts.net");

  if (!(isPrivateIPv4(here) || isTailscaleIPv4(here) || isLocalName(here))) return;

  const fix = (link) => {
    if (!link || !link.href) return;
    let url;
    try {
      url = new URL(link.href);
    } catch {
      return;
    }
    if (url.protocol !== "http:" && url.protocol !== "https:") return;
    if (url.hostname === here || !isPrivateIPv4(url.hostname)) return;
    url.hostname = here;
    link.href = url.toString();
  };

  const fixAll = (root) => {
    if (root.matches?.("a[href]")) fix(root);
    root.querySelectorAll?.("a[href]").forEach(fix);
  };

  // Links already on the page, and links Homepage adds later.
  fixAll(document);
  new MutationObserver((changes) => {
    for (const change of changes) {
      if (change.type === "attributes") fix(change.target);
      else change.addedNodes.forEach((node) => node.nodeType === 1 && fixAll(node));
    }
  }).observe(document.documentElement, {
    subtree: true,
    childList: true,
    attributes: true,
    attributeFilter: ["href"],
  });

  // Last check just before a link is used: click, middle-click, keyboard, or
  // "copy link" from the context menu.
  for (const type of ["pointerdown", "focusin", "contextmenu"]) {
    document.addEventListener(type, (event) => fix(event.target.closest?.("a[href]")), true);
  }
})();
