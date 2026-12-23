#!/usr/bin/env bash
#
# emmy.sh
#
# GWDG SCC (Slurm cluster "emmy") modules and python. Sourced by setup_cluster.sh.

PYTHON_MODULE=miniforge3/24.3.0-0

# load it now, the rest of setup_cluster.sh needs conda
module load $PYTHON_MODULE

# One A100 on a scc-gpu node, with a quarter of its 128 CPUs and 515 GB.
# The card name in gres keeps the job off the nodes split into 10 GB MIG slices.
SBATCH_GPU=(
    '#SBATCH --partition=scc-gpu'
    '#SBATCH --gres=gpu:A100:1'
    '#SBATCH --cpus-per-task=32'
    '#SBATCH --mem=125000'
)

MODULES=(
    "module load $PYTHON_MODULE"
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
