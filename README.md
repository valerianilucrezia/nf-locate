# nf-locate

Nextflow DSL2 pipeline for preprocessing long-read cancer sequencing data and running **[LOCATE v1.4](https://github.com/caravagnalab/locate)** for allele-specific copy-number inference, CN-aware haplotype-resolved methylation classification (CpG, refTSS promoter, and core TSS), and somatic SNV haplotype phasing.

The pipeline supports two sequencing designs controlled by `--shortread`:
- `shortread = false`: matched tumour–normal long-read ONT data (2 `.bam`/`.cram` files).
- `shortread = true`: tumour long-read ONT + matched normal short-read data (e.g. patient-derived organoids).

When `--run_locate true` is enabled (or via `--from_battenberg true` / `--locate_only true`), the pipeline executes the integrated LOCATE v1.4 subworkflows directly inside `docker://lvaleriani/locate:v1.4` (`LOCATE_CN`, `LOCATE_METHYLATION` / `LOCATE_METHYLATION_TUMOUR_ONLY`, and `LOCATE_SOMATIC`).

---

## Pipeline Overview

1. **Somatic variant calling** (`CLAIRS`, optional via `--run_somatic_calling true` or standalone `--somatic_only true`).
2. **Germline variant calling & read phasing** (`CLAIR3` / `MPILEUP`, `LONGPHASE` on ONT normal or `WHATSHAP` on short-read normal, `HAPLOTAG_BAM`, `HAPLOTAGPHASE`).
3. **Population phasing & Battenberg haplotype correction** (`SHAPEIT4` + `BATTENBERG_PHASE`, emitting both `*_battenberg.vcf.gz` for `LOCATE_CN` and `*_battenberg_haplotag.vcf.gz` for chromosome-scale haplotagging of short-read-normal cohorts).
4. **Haplotype-consistent tumour & normal methylation** (`HAPLOTAG_BAM_T_CORRECTED` → `SPLIT_HAPLOTYPE` → `MODKIT` + `DMR`, plus full-depth total-BAM `MODKIT_T` for unphased/LOH recovery):
   - **Matched ONT (`shortread = false`, default `methylation_shared_normal_frame = true`)**: both normal and tumour BAMs are haplotagged with normal `LONGPHASE.out.vcf`, guaranteeing exact `H1`/`H2` correspondence across the genome — including pure LOH/CNLOH arms.
   - **Short-read normal (`shortread = true`)**: tumour BAM is haplotagged with Battenberg-corrected chromosome-scale `SHAPEIT4` (`*_battenberg_haplotag.vcf.gz`).
5. **LOCATE v1.4 copy-number inference (`LOCATE_CN`)**: genome-wide DR renormalization, optional somatic VAF alignment, 30 kb binning, exact autocorrelation-aware multivariate **PELT** segmentation, segment-level Clonal HMM + SVI with calibrated 2D `(purity, ploidy)` & per-segment CN posteriors, plus genome-wide (`*_cn_plot.png`) and 4-panel inference diagnostic (`*_cn_diagnostic_plot.png`) plots.
6. **LOCATE v1.4 CN-aware methylation (`LOCATE_METHYLATION` / `LOCATE_METHYLATION_TUMOUR_ONLY`)**: oriented `(CN_h1, CN_h2)` mapping (`BUILD_CN_HAPLOTYPE_MAP`), lossless CpG table preparation (`PREPARE_TABLE_METHYLATION`), exact batched 2D quadrature **U / S / C**, **ASM**, **TSM**, **NSM**, and full-depth total-BAM **`L2_total`** classification (`CLASSIFY_POSTERIOR`), and refTSS **promoter + core TSS (±200 bp)** aggregation (`AGGREGATE_PROMOTERS`).
7. **LOCATE v1.4 somatic SNV phasing (`LOCATE_SOMATIC`)**: assigns somatic SNVs to `H1`/`H2` directly from the haplotagged tumour BAM (`PHASE_SOMATIC`), flags CN deletion conflicts and low-mappability regions, and infers haplotype-specific clonal multiplicity and timing.

<img width="4300" height="1821" alt="nextflow_pipeline" src="https://github.com/user-attachments/assets/604fc289-e60e-4e57-af64-09a22e3fd0af" />

### Tools Used
- **Variant calling**: [ClairS](https://github.com/HKU-BAL/ClairS), [Clair3](https://github.com/HKU-BAL/Clair3), [samtools mpileup](http://www.htslib.org/doc/samtools-mpileup.html)
- **Phasing & haplotagging**: [LongPhase](https://github.com/twolinin/longphase), [WhatsHap](https://github.com/whatshap/whatshap), [SHAPEIT4](https://github.com/odelaneau/shapeit4)
- **Haplotype BAF correction**: [Battenberg](https://github.com/Wedge-Oxford/battenberg) (`getMad` + `selectFastPcf`)
- **Methylation pileup**: [modkit](https://github.com/nanoporetech/modkit) (`pileup` and `dmr`)
- **Copy number, methylation & somatic phasing**: [LOCATE](https://github.com/caravagnalab/locate) (`docker://lvaleriani/locate:v1.4`)

---

## How to Run

### 1. Full end-to-end pipeline

```bash
nextflow run main.nf \
    -profile singularity \
    --input samplesheet.csv \
    --outdir results/ \
    --shortread false \
    --run_somatic_calling true \
    --run_locate true \
    --reftss_promoters /path/to/reftss_promoters.csv
```

### 2. Re-run cleanly from `BATTENBERG_PHASE` downward (`--from_battenberg true`)

Reuses already-completed upstream outputs (`split/`, `haplotagphase/`, `shapeit4/`, `longphase/` or `whatshap/`, `variant_calling/clairS/`, and normal `modkit/` when `shortread = false`) and re-runs `BATTENBERG_PHASE`, tumour haplotagging, tumour H1/H2/total `modkit`, `LOCATE_CN`, `LOCATE_METHYLATION` (or `LOCATE_METHYLATION_TUMOUR_ONLY`), and `LOCATE_SOMATIC`:

```bash
nextflow run main.nf \
    -profile singularity \
    --from_battenberg true \
    --upstream_dir /path/to/previous_results \
    --locate_samples "1395,1437,1937,1954,2009" \
    --shortread false \
    --reftss_promoters /path/to/reftss_promoters.csv \
    --outdir results_v1.4/
```

### 3. Run only LOCATE stages (`--locate_only true`) or only ClairS (`--somatic_only true`)

```bash
# LOCATE_CN + LOCATE_METHYLATION from already-completed modkit/battenberg/longphase outputs
nextflow run main.nf -profile singularity \
    --locate_only true --upstream_dir /path/to/results --locate_samples "1395" \
    --reftss_promoters /path/to/reftss_promoters.csv --outdir results_locate/

# Somatic variant calling only
nextflow run main.nf -profile singularity \
    --somatic_only true --input samplesheet.csv --outdir results_somatic/
```

---

## Samplesheet

Minimal CSV (`--input`), validated against `assets/schema_input.json`:

```csv
sampleID,tumor_alignment,tumor_alignment_index,normal_alignment,normal_alignment_index
s1,s1_tumor.bam,s1_tumor.bam.bai,s1_normal.bam,s1_normal.bam.bai
```

| Column | Description |
| ------ | ----------- |
| `sampleID` | Sample identifier. *Required* |
| `tumor_alignment` | `.bam` or `.cram` of the tumour sample. *Required* |
| `tumor_alignment_index` | `.bai`/`.crai`/`.csi` index of the tumour alignment. *Required* |
| `normal_alignment` | `.bam` or `.cram` of the normal sample. *Optional* |
| `normal_alignment_index` | `.bai`/`.crai`/`.csi` index of the normal alignment. *Optional* |

---

## Parameters

> **Note:** Pass boolean flags as lowercase `true`/`false` (e.g. `--run_locate true`), not `1`/`0` or `True`/`False`.

### General & Entry Points

| Parameter | Default | Description |
| --------- | ------- | ----------- |
| `input` | `null` | Input samplesheet CSV (required for full run and `--somatic_only`). |
| `outdir` | `null` | Output directory. *Required* |
| `shortread` | `true` | `true`: tumour ONT + normal short-read; `false`: matched tumour–normal ONT. |
| `test_chromosomes` | `null` | Optional chromosome list (e.g. `[21, 22]`); `null` = autosomes `1..22`. |
| `run_somatic_calling` | `false` | Run `CLAIRS` somatic SNV calling in the full workflow. |
| `somatic_only` | `false` | Run only `CLAIRS` and skip the rest of the pipeline. |
| `run_modkit` | `false` | Also run unsplit normal `modkit` + tumour-vs-normal `dmr`. |
| `run_locate` | `false` | Enable integrated LOCATE v1.4 subworkflows in the full workflow. |
| `from_battenberg` | `false` | Re-run from `BATTENBERG_PHASE` downward using `upstream_dir` + `locate_samples`. |
| `locate_only` | `false` | Run only `LOCATE_CN` + `LOCATE_METHYLATION` from `upstream_dir` + `locate_samples`. |
| `upstream_dir` | `null` | Completed upstream results directory for `--from_battenberg` / `--locate_only`. |
| `locate_samples` | `null` | Comma-separated sample IDs for `--from_battenberg` / `--locate_only`. |
| `locate_image` | `docker://lvaleriani/locate:v1.4` | Container image (or local `.sif` path) used by all `locate` processes. |
| `publish_dir_mode` | `copy` | Nextflow `publishDir` mode. |

### Reference Genome & Phasing Resources

| Parameter | Default | Description |
| --------- | ------- | ----------- |
| `ref_genome` / `ref_fai` | GRCh38 path | Reference FASTA and `.fai` index. |
| `vcf` / `map` / `bcf` | `null` | Directories of per-chromosome dbSNP VCFs, SHAPEIT4 genetic maps, and 1000G GRCh38 panels (auto-downloaded via `DOWNLOAD_REFERENCES` if `null`). |
| `centromere_bed` | `null` | Optional centromere BED (`chrom, start, end`) for splitting expanded CN segments. |
| `low_mappability_bed` | GRCh38 ENCODE TSV | Low-mappability regions excluded from CN inference and flagged (`in_low_mappability`) in `PHASE_SOMATIC`. |
| `model_name` / `platform` | `r941_prom_sup_g5014` / `ont_r9_guppy` | ONT basecalling model and platform string for Clair3/ClairS. |

### LOCATE v1.4 Segmentation & Copy Number

| Parameter | Default | Description |
| --------- | ------- | ----------- |
| `run_segmentation` | `true` | Run segmentation before CN inference (required for segment-pooled purity/ploidy inference). |
| `segmentation_method` | `pelt` | `pelt` (exact autocorrelation-aware multivariate PELT), `binseg`, or `clasp`. |
| `segmentation_bin_size` | `30000` | Genomic bin width in bp (`0` disables binning). |
| `segmentation_frequencies` | `baf,dr` | Signal columns for segmentation. |
| `segmentation_min_seg_size` | `12` | Minimum segment length (bins) for `pelt`/`binseg`. |
| `segmentation_bic_scale` | `6.0` | BIC penalty multiplier. |
| `segmentation_autocorr_block` | `4` | Autocorrelation noise block size (bins). |
| `segmentation_winsor_k` | `5.0` | Local rolling-median winsorization threshold in $\sigma$. |
| `segmentation_max_gap_bp` | `3000000` | Split chromosome arms across gaps `> 3 Mb`. |
| `segmentation_refine_radius` / `segmentation_min_effect` | `6` / `0.8` | Local breakpoint refinement radius and MAD effect filter. |
| `cn_steps` / `cn_lr` / `cn_guide` | `500` / `0.05` / `delta` | SVI optimization steps, learning rate, and guide (`delta` or `normal`). |
| `cn_hidden_dim` / `cn_sample_type` | `6` / `clinical` | Max CN per allele and purity/ploidy prior family (`clinical` or `cell_line`). |
| `cn_prior_purity` / `cn_prior_ploidy` | `null` / `null` | Optional soft prior anchors (learned from data unless `cn_fix_* = true`). |
| `cn_posterior_block_size` | `500.0` | Effective SNP block size for calibrated 2D `(purity, ploidy)` and CN posteriors. |
| `cn_same_haplotag_frame` / `cn_accept_provisional` | `true` / `true` | Emit oriented `(CN_h1, CN_h2)` intervals in the exact BAM haplotag frame. |

### LOCATE v1.4 Methylation & Promoter/TSS Aggregation

| Parameter | Default | Description |
| --------- | ------- | ----------- |
| `methylation_shared_normal_frame` | `true` | Matched ONT: haplotag both normal and tumour BAMs with normal `LONGPHASE` VCF so `H1`/`H2` align across the genome (including LOH). |
| `methylation_model` / `methylation_engine` | `binomial` / `quadrature` | Likelihood (`binomial`/`betabinom`) and engine (`quadrature` exact 2D default, or `svi`). |
| `methylation_grid_size` | `101` | Quadrature grid resolution per axis. |
| `methylation_tau_lo` / `methylation_tau_hi` | `0.30` / `0.70` | `U / S / C` methylation state boundaries. |
| `run_methylation_taxonomy` | `true` | Run `AGGREGATE_PROMOTERS` (requires `--reftss_promoters`). |
| `reftss_promoters` | `null` | refTSS promoter table CSV (`gene,chrom,strand,tss_start,tss_end,prom_start,prom_end`). |
| `methylation_tss_flank` | `200` | Half-window in bp around refTSS clusters for core TSS aggregation (`*_tss_reftss.csv`). |
| `imprinted_genes` | `null` | Optional gene list to exclude imprinted promoters. |
| `methylation_p_asm_threshold` / `_tsm_` / `_nsm_` | `0.9` | Posterior probability thresholds for promoter/TSS fractions. |

---

## Compute Resources

Process resource labels live in [config/base.config](config/base.config) (with `config/gel.config` available for Genomics England / HPC overrides):

| Label | CPUs / Memory / Time | Key processes |
| ----- | -------------------- | ------------- |
| `process_single` | `1` / `10 GB * attempt` / `1 h` | Lightweight table/index steps |
| `process_low` | `4` / `20 GB * attempt` / `1 h` | `SEGMENTATION`, `CN_PLOT`, `CN_DIAGNOSTIC_PLOT`, `PHASE_SOMATIC`, `BATTENBERG_PHASE` |
| `process_medium` | `8` / `30 GB * attempt` / `2 h` | `HAPLOTAG_BAM`, `MODKIT`, `SHAPEIT4` |
| `process_high` | `4` / `16 GB * attempt` / `6 h` | `CN_INFERENCE` (segment-level HMM, `<1 GB` typical), `CLASSIFY_POSTERIOR` (exact 2D quadrature, `~350 MB` per 100k CpGs), `LONGPHASE` |
| `process_high_mem` | `4` / `32 GB * attempt` / `8 h` | High-memory fallback label |
| `process_high_long` | `12` / `80 GB * attempt` / `48 h` | `CLAIR3`, `CLAIRS` |

---

## Outputs

All outputs are published under `${outdir}` (see `config/*.config` for exact patterns):

| Directory / File | Description |
| ---------------- | ----------- |
| `variant_calling/` | Germline (`clair3/` / `mpileup/`) and somatic (`clairS/`) VCFs. |
| `longphase/` or `whatshap/` | Phased normal VCFs. |
| `haplotag/` / `haplotagphase/` / `shapeit4/` | Initial tumour haplotagging, read phasing, and population-phased VCFs. |
| `battenberg_phase/{sampleID}/` | Per-chromosome `*_battenberg.vcf.gz` (for `LOCATE_CN`) and `*_battenberg_haplotag.vcf.gz` (for short-read-normal haplotagging), plus genome-wide concatenated VCF. |
| `haplotag_corrected/{sampleID}/` | Final haplotagged tumour BAMs (`HP`/`PS` tags in the shared normal `LONGPHASE` frame for matched ONT, or Battenberg-corrected `SHAPEIT4` frame for short-read normal). |
| `modkit/{sampleID}/` | Per-haplotype (`H1`/`H2`) and full-depth total-BAM (`Tumor_*`) bedMethyl files (`.bed.gz` + `.tbi`). |
| `locate/{sampleID}/tables/` | Genome-wide DR-normalized BAF/DR/(VAF) table, binned chromosome tables, and lossless per-chromosome methylation tables. |
| `locate/{sampleID}/segmentation/` | Per-chromosome PELT breakpoints and merged genome-wide breakpoints CSV. |
| `locate/{sampleID}/cn/` | Genome-wide CN calls (`*_cn.csv`), expanded segments (`*_cn_segments.csv`), purity/ploidy summary with 2D posteriors (`*_purity_ploidy.csv`), per-segment CN posteriors (`*_segment_posteriors.csv`), diagnostics `.npz`, and **2 QC plots**: **`{sampleID}_cn_plot.png`** (genome-wide BAF/DR/VAF/CN/`P(MAP)` tracks) and **`{sampleID}_cn_diagnostic_plot.png`** (4-panel ELBO, purity/ploidy posteriors, and 2D landscape). |
| `locate/{sampleID}/cn_haplotype_map/` | Per-chromosome oriented `(CN_h1, CN_h2)` intervals in the BAM haplotag frame. |
| `locate/{sampleID}/methylation/classify_posterior/` | Per-chromosome CpG posteriors (`betaT`, `L2` U/S/C, `L1L2`, `P_ASM`, matched `L4`/`P_TSM`/`P_NSM`, and total-BAM `L2_total`). |
| `locate/methylation/promoters/{sampleID}_promoters_reftss.csv` | Genome-wide refTSS promoter summary (including LOH/CNLOH retained-allele TSM/NSM and total-BAM `L2_total` fractions; per-chromosome CSVs under `locate/{sampleID}/methylation/promoters/`). |
| `locate/methylation/tss/{sampleID}_tss_reftss.csv` | Genome-wide core TSS (`±200 bp` around refTSS clusters) summary (per-chromosome CSVs under `locate/{sampleID}/methylation/tss/`). |
| `locate/somatic/{sampleID}_somatic_phased.csv` | Genome-wide somatic SNVs phased to `H1`/`H2` with Bayesian posteriors, CN deletion-conflict checks, clonal multiplicity/timing, and `in_low_mappability` flags (per-chromosome CSVs under `locate/{sampleID}/somatic/`). |
| `pipeline_info/` | Nextflow execution report, timeline, trace, and DAG. |
