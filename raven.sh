#!/usr/bin/env bash
#
# raven.sh
#
# Raven modules and python. Sourced by setup_cluster.sh.

PYTHON_MODULE=python-waterboa/2026.07

# load the python module now, the rest of setup_cluster.sh needs conda
module load $PYTHON_MODULE

# One A100 on a shared node, with the CPU and memory share that goes with it.
# No partition line: the submit filter picks it from the resource request.
SBATCH_GPU=(
    '#SBATCH --constraint="gpu"'
    '#SBATCH --gres=gpu:a100:1'
    '#SBATCH --cpus-per-task=18'
    '#SBATCH --mem=125000'
)

MODULES=(
    "module load $PYTHON_MODULE"
    'module load amber/24 gcc/12 impi/2021.9'
    'module load cuda/13.0'
    # runs containers, e.g. Rosetta from ~/bin/rosetta.sif
    'module load apptainer'
)

for line in "${MODULES[@]}"; do
    if grep -qxF "$line" ~/.bashrc; then
        echo "Already in bashrc: $line"
    else
        echo "$line" >> ~/.bashrc
        echo "Added to bashrc:   $line"
    fi
done
