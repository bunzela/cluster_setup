#!/usr/bin/env bash
#
# setup_cluster.sh
#
#   mkdir -p ~/bin && cd ~/bin
#   git clone https://github.com/bunzela/cluster_setup.git
#   bash cluster_setup/setup_cluster.sh

set -e

# ------------------------------- settings -------------------------------------

# AIzymes needs access to the private AIzymes_dev repository. Workshop students
# do not have it, so the clone would fail and take the whole script with it.
# Override from the command line:  AIZYMES=False bash setup_cluster.sh
AIZYMES=${AIZYMES:-True}
# Boltz has its own conda env and needs no private repository.
# Override from the command line:  BOLTZ=False bash setup_cluster.sh
BOLTZ=${BOLTZ:-True}
ENV_NAME=py311

# torch wheels for Viper, matched to the ROCm on the machine
ROCM_INDEX=https://download.pytorch.org/whl/rocm6.4

PORT_MIN=1024
PORT_MAX=65535

USER=$(id -un)

# ------------------------------ which cluster ---------------------------------

CLUSTER=$(scontrol show config | grep ClusterName | awk '{print $3}')

if [[ "$CLUSTER" != "raven" && "$CLUSTER" != "viper" && "$CLUSTER" != "emmy" ]]; then
    echo "Unsupported cluster: $CLUSTER"
    exit 1
fi

echo "Cluster: $CLUSTER"

# Asked up front. The installs below take a while, and a failure in any of them
# should not cost the question as well.
read -p "Jupyter port ($PORT_MIN-$PORT_MAX): " PORT

if [[ ! "$PORT" =~ ^[0-9]+$ ]] || (( PORT < PORT_MIN || PORT > PORT_MAX )); then
    echo "Not a usable port: $PORT"
    exit 1
fi

# ------------------------------- permissions ----------------------------------

# /u and /ptmp are MPCDF paths
if [[ "$CLUSTER" == "emmy" ]]; then
    echo "Permissions left as they are on $CLUSTER"
elif getfacl -cp /u/$USER | grep -q '^default:group::r'; then
    echo "Permissions already set, nothing changed"
else
    # make all files in home and ptmp readable for the group
    setfacl -R -m u::rwX,g::rX,o::--- /{u,ptmp}/$USER
    find /{u,ptmp}/$USER -type d -exec setfacl -d -m u::rwx,g::rx,o::--- {} +
    # only the ones that exist, a fresh account usually has no ~/.gnupg
    for d in ~/.ssh ~/.gnupg; do
        [[ -e "$d" ]] || continue
        setfacl -b -k "$d"
        chmod -R go= "$d"
    done
    echo "Permissions changed"
fi

# --------------------- modules and python, per cluster ------------------------

if ! type module &>/dev/null; then
    echo "module command not found"
    exit 1
fi

source "$(dirname "$0")/$CLUSTER.sh"

# ----------------------- conda environment, shared ----------------------------

# conda init is not allowed on MPCDF systems, the shell hook replaces it
eval "$(conda shell.bash hook)"

if conda env list | awk '{print $1}' | grep -qx "$ENV_NAME"; then
    echo "Conda env already there: $ENV_NAME"
else
    conda create -n $ENV_NAME python=3.11 -y
    echo "Conda env created: $ENV_NAME"
fi

conda activate $ENV_NAME

# torch goes first, so that fair-esm and friends find it already satisfied
# instead of pulling a CUDA build from PyPI
if [[ "$CLUSTER" == "viper" ]]; then
    # AMD MI300A, CUDA wheels would install and then ignore the GPU
    pip install torch torchvision --index-url $ROCM_INDEX
else
    # Nvidia A100 on Raven and SCC, the default wheels are CUDA builds
    pip install torch torchvision
fi

# Both tools skip whatever is already present, so this also repairs an
# environment left half-installed by an interrupted run.
# conda first, then pip, so conda does not overwrite pip-installed files
# SCC has no Amber module, so AmberTools (tleap, sander, cpptraj) comes from conda-forge
if [[ "$CLUSTER" == "emmy" ]]; then
    conda install -c conda-forge ambertools -y
fi
conda install -c conda-forge mdtraj mdanalysis libnetcdf scikit-learn -y
pip install rdkit notebook ipywidgets pytraj umap-learn fair-esm transformers ipykernel \
            jupyterlab jupyter_server

python -m ipykernel install --user --name $ENV_NAME --display-name "Python ($ENV_NAME)"

# The AI controller's ESM model, into the HuggingFace cache in home.
# Compute nodes have no network, so it has to be fetched here on the login node.
python -c "from transformers import EsmTokenizer, EsmModel; m = 'facebook/esm2_t6_8M_UR50D'; EsmTokenizer.from_pretrained(m); EsmModel.from_pretrained(m)"
echo "ESM model cached"

# --------------------------------- aizymes -------------------------------------

if [[ "$AIZYMES" == "True" ]]; then
    source "$(dirname "$0")/aizymes.sh"
else
    echo "AIZYMES is $AIZYMES, skipping AIzymes setup"
fi

# ---------------------------------- boltz --------------------------------------

if [[ "$BOLTZ" == "True" ]]; then
    source "$(dirname "$0")/boltz.sh"
    # Boltz weights and CCD into ~/.boltz, also when the env was already there.
    # Compute nodes have no network, so they have to be fetched here on the login node.
    # Agg in case this runs from a Jupyter terminal, whose inline backend the boltz env lacks.
    MPLBACKEND=Agg conda run -n $BOLTZ_ENV python -c "from pathlib import Path; from boltz.main import download_boltz2; c = Path('~/.boltz').expanduser(); c.mkdir(exist_ok=True); download_boltz2(c)"
    echo "Boltz weights cached in ~/.boltz"
else
    echo "BOLTZ is $BOLTZ, skipping Boltz setup"
fi

# -------------------------------- jupyter.sh ----------------------------------

# --port-retries=0: without it jupyter quietly moves to the next free port when
# $PORT is taken, and the tunnel then points at nothing.
cat > ~/jupyter.sh <<EOF
#!/usr/bin/env bash

jupyter lab --no-browser --port=$PORT --port-retries=0
EOF

chmod +x ~/jupyter.sh
echo "Wrote ~/jupyter.sh on port $PORT"

# ----------------------------- sbatch_jupyter.sh ------------------------------

# Same thing on a GPU node instead of the login node. The quoted \$ are left for
# the job to expand, everything unquoted is baked in now.
cat > ~/sbatch_jupyter.sh <<EOF
#!/usr/bin/env bash
#SBATCH --job-name=Jupyter
$(printf '%s\n' "${SBATCH_GPU[@]}")
#SBATCH --nodes=1
#SBATCH --ntasks=1
#SBATCH --time=05:00:00
#SBATCH --output=_jupyter_%j.log
#SBATCH --error=_jupyter_%j.log

cd "\$HOME" || exit 1

# Not "source ~/.bashrc": a batch job is not interactive, and the usual guard at
# the top of .bashrc returns before reaching the lines this script appended.
module load $PYTHON_MODULE
eval "\$(conda shell.bash hook)"
conda activate $ENV_NAME

echo "========================================================================"
echo " node \$(hostname)   port $PORT"
echo ""
echo " On your own computer:"
echo "   ssh -J \$USER@gate1.mpcdf.mpg.de -L $PORT:\$(hostname):$PORT \$USER@$CLUSTER.mpcdf.mpg.de"
echo ""
echo " Then open the 127.0.0.1:$PORT link printed below."
echo "========================================================================"

jupyter lab --no-browser --ip=0.0.0.0 --port=$PORT --port-retries=0
EOF

chmod +x ~/sbatch_jupyter.sh
echo "Wrote ~/sbatch_jupyter.sh on port $PORT"

# -------------------------------- bashrc --------------------------------------

BASHRC_LINES=(
    'export PYTHONNOUSERSITE=1'
    'eval "$(conda shell.bash hook)"'
    "conda activate $ENV_NAME"
)

for line in "${BASHRC_LINES[@]}"; do
    if grep -qxF "$line" ~/.bashrc; then
        echo "Already in bashrc: $line"
    else
        echo "$line" >> ~/.bashrc
        echo "Added to bashrc:   $line"
    fi
done

# --------------------------------- finish -------------------------------------

# Sourcing .bashrc here would only change this script's own shell, which is
# about to exit. The user has to do it in theirs.
echo ""
echo "Done. Now run:  source ~/.bashrc"
echo "  login node : ~/jupyter.sh"
echo "  GPU node   : sbatch ~/sbatch_jupyter.sh   then read _jupyter_<jobid>.log"
