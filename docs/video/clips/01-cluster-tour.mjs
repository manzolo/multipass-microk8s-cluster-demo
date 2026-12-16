// A Kubernetes cluster on Multipass: create, check, use, destroy.
// Stage: docs/video/prepare.sh  (no VM of demo, no .loc routing, fresh checkout with .env.local)
import { sleep, openTerm, focusTerm, focusBrowser, dialog, keys, asDemo, stamp, waitPrompt } from "./lib.mjs";

const REPO = "https://github.com/manzolo/multipass-microk8s-cluster-demo";
const K = "multipass exec k8s-main -- kubectl";

export const title = {
  en: "A Kubernetes cluster on Multipass in five minutes",
  it: "Un cluster Kubernetes su Multipass in cinque minuti",
};

export const cues = [
  { id: "intro", en: "A real Kubernetes cluster on your PC: Multipass virtual machines, MicroK8s and a DNS server of its own",
    it: "Un cluster Kubernetes vero sul tuo PC: macchine virtuali Multipass, MicroK8s e un DNS tutto suo" },
  { id: "config", en: "The configuration is a file: the Ubuntu and MicroK8s versions, how many workers, which demo applications",
    it: "La configurazione sta in un file: versione di Ubuntu e di MicroK8s, quanti worker, quali applicazioni di prova" },
  { id: "create", en: "One command creates everything: the DNS server, the main node, the worker template and the cloned workers",
    it: "Un comando crea tutto: il DNS, il nodo principale, il modello dei worker e i worker clonati" },
  { id: "create-end", en: "Then it installs metrics-server and the demo applications, and at the end it checks by itself that everything works",
    it: "Poi installa metrics-server e le applicazioni di prova, e alla fine controlla da solo che tutto funzioni" },
  { id: "list", en: "Here are the machines: the DNS server, the main node, two workers and the template, stopped",
    it: "Ecco le macchine: il DNS, il nodo principale, due worker e il modello, spento" },
  { id: "verify", en: "You can run the check again whenever you want: nodes, pod network, DNS, applications and ports",
    it: "Il controllo si può rifare quando vuoi: nodi, rete dei pod, DNS, applicazioni e porte" },
  { id: "nodes", en: "The nodes are ready, and metrics-server tells how hard they work",
    it: "I nodi sono pronti, e metrics-server dice quanto lavorano" },
  { id: "pods", en: "The pods of the demo application are spread over all the nodes",
    it: "I pod dell'applicazione di prova sono sparsi su tutti i nodi" },
  { id: "browser", en: "The application answers in the browser, with a name in the cluster's domain",
    it: "L'applicazione risponde dal browser, con un nome nel dominio del cluster" },
  { id: "reload", en: "And every request is served by a different pod",
    it: "E a ogni richiesta risponde un pod diverso" },
  { id: "menu", en: "For everything else there is a menu: add and remove nodes, the Nginx load balancer, Rancher, the applications",
    it: "Per tutto il resto c'è un menu: aggiungere e togliere nodi, il bilanciatore Nginx, Rancher, le applicazioni" },
  { id: "destroy", en: "And when you are done, one command deletes everything, only the machines of the project",
    it: "E quando hai finito, un comando cancella tutto, solo le macchine del progetto" },
];

export async function setup(d) {
  await d.page.goto(REPO);
  await d.page.waitForLoadState("networkidle");
  await d.page.locator("article.markdown-body").first().scrollIntoViewIfNeeded();
  await d.page.evaluate(() => window.scrollTo(0, 0));
  d.vm("DISPLAY=:0 ~/lab/video/mv.py 1500 820 0.1");
}

export async function run(d) {
  const p = d.page;

  // 1. The README
  await d.cue("intro");
  await d.hover(p.locator("article.markdown-body h1, article.markdown-body h2").first());
  await sleep(1500);
  await d.scroll(700, 4000);
  await sleep(1500);

  // 2. The configuration
  await openTerm(d);
  await d.cue("config");
  await d.run("cat .env.local");
  await sleep(4000);

  // 3-4. The creation, about six minutes, fast-forwarded
  await d.cue("create");
  await d.run("clear", { record: false });
  d.ff(12);
  const created = stamp(d);
  await d.run("./create_kube_vms.sh", { wait: false });
  await sleep(150000);
  await d.cue("create-end");
  await waitPrompt(d, created);
  d.ffEnd();
  await sleep(4000);

  // Off camera: .loc names on this machine, through the cluster's DNS server
  asDemo(d, "cd ~/lab/multipass-microk8s-cluster-demo && bash -c 'source script/bootstrap.sh && add_dns_to_host' >/dev/null");

  // 5. The machines
  await d.cue("list");
  await d.run("clear", { record: false });
  await d.run("multipass list");
  await sleep(4000);

  // 6. The check
  await d.cue("verify");
  await d.run("clear", { record: false });
  await d.run("./verify_cluster.sh", { timeout: 300000 });
  await sleep(5000);

  // 7. Nodes and metrics
  await d.cue("nodes");
  await d.run("clear", { record: false });
  await d.run(`${K} get nodes`);
  await sleep(2000);
  await d.run(`${K} top nodes`);
  await sleep(4000);

  // 8. Pods on the workers
  await d.cue("pods");
  await d.run("clear", { record: false });
  await d.run(`${K} get pods -n demo-go -o wide`);
  await sleep(5000);

  // 9. The browser
  await focusBrowser(d);
  await p.goto("http://k8s-node1.loc:31001/");
  await p.waitForLoadState("load");
  await p.evaluate(() => { document.body.style.zoom = "2.2"; });
  await d.cue("browser");
  await sleep(3500);

  // 10. One request, one pod: the browser keeps its connection (always the same pod), curl does not
  await focusTerm(d);
  await d.cue("reload");
  await d.run("clear", { record: false });
  await d.run("for i in 1 2 3 4 5 6; do curl -s http://k8s-node1.loc:31001/ | grep hostname; done");
  await sleep(4500);

  // 11. The menu
  await d.cue("menu");
  await d.run("clear", { record: false });
  const menu = stamp(d);
  await d.run("./menu.sh", { wait: false });
  await dialog(d, "Kubernetes Cluster Management");
  await keys(d, "Down", "Down", "Down", "Down");
  await sleep(1200);
  await keys(d, "Home", "Return");
  await dialog(d, "Cluster Management");
  await sleep(3500);
  await keys(d, "Escape");
  await dialog(d, "Kubernetes Cluster Management");
  await keys(d, "End");
  await sleep(800);
  await keys(d, "Return");             // Exit: back to the prompt
  await waitPrompt(d, menu, 30000);

  // 12. Destroy
  await d.cue("destroy");
  await d.run("clear", { record: false });
  d.ff(8);
  await d.run("./destroy_kube_vms.sh --yes", { timeout: 600000 });
  d.ffEnd();
  await d.run("multipass list");
  await sleep(4000);
}
