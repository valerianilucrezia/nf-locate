#!/usr/bin/env nextflow

process PHASE_SOMATIC {
    tag "${meta.sampleID}-${meta.chr}"
    label "process_low"
    label "error_retry"
    container { params.locate_image }

    input:
      tuple val(meta), path(somatic_vcf), path(haplotagged_bam), path(haplotagged_bai), path(cn_map, stageAs: 'opt_cn/*'), path(purity_ploidy), path(low_mappability_bed, stageAs: 'opt_lm/*')

    output:
      tuple val(meta), path('*_somatic_phased.csv'), emit: 'phased'

    script:
    def has_cn  = cn_map.toString().tokenize('/').last() != 'NO_FILE'
    def has_lm  = low_mappability_bed.toString().tokenize('/').last() != 'NO_FILE'
    def cn_arg  = has_cn ? "--cn-map ${cn_map}" : ''
    def map_arg = has_lm ? "--low-mappability-bed ${low_mappability_bed}" : ''
    """
    export OMP_NUM_THREADS=1 MKL_NUM_THREADS=1 OPENBLAS_NUM_THREADS=1
    rho=\$(awk -F',' 'NR==1{for(i=1;i<=NF;i++) if(\$i=="purity") c=i} NR==2{print \$c}' ${purity_ploidy})
    test -n "\$rho" || { echo 'Missing purity in ${purity_ploidy}' >&2; exit 1; }
    locate somatic phase \\
        --vcf ${somatic_vcf} \\
        --bam ${haplotagged_bam} \\
        --chrom ${meta.chr} \\
        ${cn_arg} \\
        ${map_arg} \\
        --purity \${rho} \\
        --output ${meta.sampleID}_${meta.chr}_somatic_phased.csv
    """
}
