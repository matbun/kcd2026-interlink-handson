# Kubernetes Meets HPC: the hands-on

KCD Suisse Romande 2026, 9 December. Every command of the slides, to copy from here.

You get a CERN temporary account `cscNNN`. On lxplus, `$USER` is that account, and your namespace,
your Kueue queue `hpc-cscNNN` and your Slurm user at the HPC site all carry that name. The HPC
site is simulated: a Slurm cluster on Kubernetes VMs, with fake GPUs.

## Setting up your environment

1. SSH into lxplus with your account, forwarding two ports for your browser (JupyterHub on
   http://localhost:8000, MLflow on http://localhost:8001):

   ```bash
   ssh -L 8000:188.184.76.179:80 -L 8001:188.184.76.179:5000 cscNNN@lxplus.cern.ch
   ```

2. Download the kubeconfig ([`sso-config`](sso-config) in this repo: a cluster and a CERN SSO
   login, no credentials):

   ```bash
   curl -o ~/sso-config https://raw.githubusercontent.com/matbun/kcd2026-interlink-handson/main/sso-config
   ```

3. Log in with CERN SSO. `kubectl auth whoami` prints a link: open it **in a private browser
   window**, log in as `cscNNN`, and paste the code back. It should print `sub:cscNNN`.

   ```bash
   export KUBECONFIG=~/sso-config
   kubectl oidc-login clean
   kubectl auth whoami
   kubectl config set-context --current --namespace=$USER
   kubectl get po
   ```

4. Get your files: the examples, with your own queue already in them, this cheat sheet
   (`handson.txt`) and `demo.sh`, which runs the steps one at a time (`~/kcd/demo.sh 1`).

   ```bash
   kubectl get cm examples -o jsonpath={.data.get} | bash
   ```

If `kubectl auth whoami` shows someone else: `kubectl oidc-login clean`, then the link again in a
private window. If kubectl asks to log in again later, it is the same browser step.


## 1. Offload a single pod

```bash
cd ~/kcd
cat pod.yaml
kubectl apply -f pod.yaml
kubectl get pods -o wide -w
```

Ctrl-C once hello shows ExitCode:0 on node hpc-vk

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

```bash
kubectl get pods -n fry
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
