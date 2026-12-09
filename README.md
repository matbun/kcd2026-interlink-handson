# Kubernetes Meets HPC: the hands-on

KCD Suisse Romande 2026, 9 December. The slides: [on Google Drive](https://docs.google.com/presentation/d/1KweO7mObupWH5fhMX3xEh5AyFN4zccO-/edit). Every command of the slides is below, to copy from here; the
files they use are in this repo.

You get a CERN temporary account `cscNNN`. On lxplus, `$USER` is that account, and your namespace,
your Kueue queue `hpc-cscNNN` and your Slurm user at the HPC site all carry that name. The HPC
site is simulated: a Slurm cluster on Kubernetes VMs, with fake GPUs.

## Setting up your environment

1. SSH into lxplus with your account, forwarding two ports for your browser (JupyterHub on
   http://localhost:8000, MLflow on http://localhost:8001):

   ```bash
   ssh -L 8000:188.184.76.179:80 -L 8001:188.184.76.179:5000 cscNNN@lxplus.cern.ch
   ```

2. Get the files: this repo into `~/kcd`, then your account into the examples, so that their
   queue `hpc-cscNNN` becomes yours:

   ```bash
   git clone https://github.com/matbun/kcd2026-interlink-handson ~/kcd
   sed -i "s/cscNNN/$USER/g" ~/kcd/*.yaml
   ```

3. Log in with CERN SSO ([`sso-config`](sso-config) is the kubeconfig: a cluster and a CERN SSO
   login, no credentials). `kubectl auth whoami` prints a link: open it **in a private browser
   window**, log in as `cscNNN`, and paste the code back. It should print `sub:cscNNN`.

   ```bash
   export KUBECONFIG=~/kcd/sso-config
   kubectl oidc-login clean
   kubectl auth whoami
   kubectl config set-context --current --namespace=$USER
   kubectl get po
   ```

4. Open your HPC terminal, and keep it open all along: every job of the hands-on shows up there.
   First the key of your Slurm user, from your namespace:

   ```bash
   mkdir -p ~/.ssh && kubectl get secret hpc-credentials -o jsonpath='{.data.ssh-privatekey}' | base64 -d > ~/.ssh/kcd-hpc && chmod 600 ~/.ssh/kcd-hpc
   ```

   Then, in a second terminal: lxplus, the HPC site's login node (answer `yes` to its host key
   the first time), its 7 compute nodes with 8 (fake) GPUs each, and your jobs every 2 s:

   ```bash
   ssh cscNNN@lxplus.cern.ch
   ssh -i ~/.ssh/kcd-hpc -o IdentitiesOnly=yes -p 32222 $USER@188.185.43.169
   sinfo -N -p batch -o "%N %c %m %G %T"
   watch -n 2 squeue --me
   ```

5. `~/kcd/demo.sh 1` runs chapter 1 one command at a time (Enter runs, `s` skips, `q` quits), or
   copy the commands from below.

If `kubectl auth whoami` shows someone else: `kubectl oidc-login clean`, then the link again in a
private window. If kubectl asks to log in again later, it is the same browser step. A new terminal
on lxplus needs `export KUBECONFIG=~/kcd/sso-config` again.


## The files

- [`pod.yaml`](pod.yaml) (chapter 1, 5): A bare Pod that runs at the Slurm site.
- [`pod-gpu.yaml`](pod-gpu.yaml) (not in the chapters): A GPU variants of hello pod.
- [`notebook.yaml`](notebook.yaml) (not in the chapters): JupyterLab at the Slurm site, reached from the cluster.
- [`mlflow.yaml`](mlflow.yaml) (chapter 2): A job at the Slurm site that logs to the MLflow of the Kubernetes cluster.
- [`forward-refused.yaml`](forward-refused.yaml) (chapter 2): A reverse forward to a target the site's executor does not allow.
- [`trainjob.yaml`](trainjob.yaml) (chapter 6): Distributed PyTorch training with Kubeflow Trainer, run at the Slurm site.
- [`trainjob-mlflow.yaml`](trainjob-mlflow.yaml) (not in the chapters): A Kubeflow Trainer job on ONE node of the Slurm site that logs its loss to the cluster's MLflow through the reverse tunnel.
- [`llm.yaml`](llm.yaml) (chapter 4): An LLM served at the Slurm site and reached as an OpenAI API through a Service of the cluster.
- [`handson.txt`](handson.txt): every command below, in the order of the slides; [`demo.sh`](demo.sh) runs them one at a time.

- [`jupyterhub-values.yaml`](jupyterhub-values.yaml): the room's JupyterHub (its Helm values): the login, and under `singleuser` the notebook pod it starts in your namespace with your queue, the tunnel annotations and one GPU.


## 1. Offload a single pod

```bash
cd ~/kcd
cat pod.yaml
kubectl apply -f pod.yaml
kubectl get pods -o wide -w
```

Ctrl-C once hello shows ExitCode:0 on node hpc-vk; meanwhile your HPC terminal shows its Slurm job running (ST R) for 45 s

```bash
kubectl get workloads
kubectl logs hello
kubectl delete pod hello
```


## 2. Networking: the job reaches MLflow on the cluster; other targets are refused

```bash
cat mlflow.yaml
kubectl apply -f mlflow.yaml
kubectl wait --for=condition=complete job/mlflow-demo --timeout=5m
kubectl logs job/mlflow-demo
```

then in the browser: http://localhost:8001, experiment "workshop", your run slurm-job-&lt;id&gt;

```bash
cat forward-refused.yaml
kubectl apply -f forward-refused.yaml
kubectl wait --for=condition=failed job/forward-refused --timeout=2m
kubectl get pods -l job-name=forward-refused -o jsonpath='{.items[0].status.message}'; echo
kubectl delete job mlflow-demo forward-refused
```


## 3. A notebook at the HPC site through JupyterHub

```bash
kubectl get secret jupyterhub -o jsonpath='{.data.password}' | base64 -d; echo
```

browser: http://localhost:8000, user $USER (e.g. csc007), that password, Start

in a notebook cell:

```python
!nvidia-smi
!hostname; echo $SLURM_JOB_ID
import mlflow, os
mlflow.set_experiment("workshop")
with mlflow.start_run(run_name="notebook-" + os.environ["USER"]):
    mlflow.log_metric("answer", 42)
```

```bash
kubectl get pods -o wide
```

stop it: File &gt; Hub Control Panel &gt; Stop My Server


## 4. LLM inference: the AI gateway (LiteLLM) and a model served at the HPC site

```bash
KEY=$(kubectl get secret litellm -o jsonpath='{.data.api-key}' | base64 -d)
curl -s http://188.184.76.179:4000/v1/chat/completions -H "Authorization: Bearer $KEY" -H 'Content-Type: application/json' -d '{"model": "qwen-hpc", "messages": [{"role": "user", "content": "What is Slurm?"}]}' | python3 -m json.tool
```

your own model at the site (stop your notebook first)

```bash
cat llm.yaml
kubectl apply -f llm.yaml
kubectl get pods -w
```

Ctrl-C once llm-... is 1/1 Running

```bash
PORT=$((10000 + 10#${USER#csc}))
kubectl port-forward svc/shadow-llm-$USER $PORT:8080 &
until curl -sf localhost:$PORT/health; do sleep 2; done
curl -s localhost:$PORT/v1/chat/completions -H 'Content-Type: application/json' -d '{"messages": [{"role": "user", "content": "What is Kubernetes?"}]}' | python3 -m json.tool
kill %1; kubectl delete job llm
```


## 5. Multi-tenancy: your namespace, your quota, your Slurm user

Inside kueue-offload (slide "Inside kueue-offload"): your executor is a pod of your namespace, with three containers (the executor, interLink's API server, the Slurm plugin) and your key

```bash
kubectl get pods
kubectl apply -f pod.yaml
kubectl get workloads -w -o custom-columns='NAME:.metadata.name,CHECK:.status.admissionChecks[0].state,MESSAGE:.status.admissionChecks[0].message'
```

Ctrl-C once the message says completed. CHECK Pending: Slurm's start estimate, then the job queued (your HPC terminal shows it); Ready: the job started, so Kueue admits the Workload and the pod runs

```bash
kubectl get offloadrequests
```

the request the controller wrote for your executor, with the Slurm job id it got back

```bash
kubectl delete pod hello
```

The shared namespaces (fry: the gateway's model; jupyterhub, litellm, mlflow...) you can read but not change; kube-system not even read

```bash
kubectl get pods -n fry
kubectl run probe -n fry --image=busybox --dry-run=server
kubectl get pods -n kube-system
kubectl get localqueue
kubectl describe cohort hpc-$USER-project
mkdir -p ~/.ssh && kubectl get secret hpc-credentials -o jsonpath='{.data.ssh-privatekey}' | base64 -d > ~/.ssh/kcd-hpc && chmod 600 ~/.ssh/kcd-hpc
ssh -i ~/.ssh/kcd-hpc -o IdentitiesOnly=yes -p 32222 $USER@188.185.43.169 'whoami; sinfo; squeue --me; sacct -X'
```


## 6. Gang scheduling: one distributed TrainJob, one Slurm job on 2 nodes

```bash
cat trainjob.yaml
kubectl apply -f trainjob.yaml
kubectl get workloads
kubectl wait --for=condition=Complete trainjob/torch-ddp --timeout=10m
kubectl get pods -o wide
kubectl logs -l jobset.sigs.k8s.io/jobset-name=torch-ddp --prefix --tail=-1
kubectl delete trainjob torch-ddp
```

5 nodes is more than your quota (4 CPUs): all or nothing, so nothing starts

```bash
sed 's/numNodes: 2/numNodes: 5/' trainjob.yaml | kubectl apply -f -
kubectl get workloads
kubectl delete trainjob torch-ddp
```
