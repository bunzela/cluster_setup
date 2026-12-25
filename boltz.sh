#!/usr/bin/env bash
#
# boltz.sh
#
# Boltz setup, in its own conda env. Sourced by setup_cluster.sh when BOLTZ=True.

BOLTZ_ENV=boltz

if conda env list | awk '{print $1}' | grep -qx "$BOLTZ_ENV"; then
    echo "Boltz already installed: conda env $BOLTZ_ENV, skipping"
    return
fi

# ------------------------------- gpu stack -------------------------------------

if [[ "$CLUSTER" == "viper" ]]; then
    # boltz has no ROCm extra, so this is a CPU build on Viper
    BOLTZ_SPEC="boltz"
else
    BOLTZ_SPEC="boltz[cuda]"
fi

echo "Boltz on $CLUSTER: $BOLTZ_SPEC"

# ------------------------------- boltz env -------------------------------------

conda create -n $BOLTZ_ENV python=3.11 -y
echo "Conda env created: $BOLTZ_ENV"

conda activate $BOLTZ_ENV

conda install -c conda-forge jq openbabel -y
pip install matplotlib gemmi rdkit

if [[ "$CLUSTER" == "viper" ]]; then
    pip install torch torchvision --index-url $ROCM_INDEX
fi

pip install -U "$BOLTZ_SPEC"

conda activate $ENV_NAME
