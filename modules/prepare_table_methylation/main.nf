#!/usr/bin/env nextflow

process PREPARE_TABLE_METHYLATION {
    tag "${meta.sampleID}-${meta.chr}"
    label "process_low"
    label "error_retry"
    container { params.locate_image }

    input:
      tuple val(meta), path(h1_tumor), path(h1_tumor_tbi), path(h2_tumor), path(h2_tumor_tbi), path(h1_normal, stageAs: 'opt_h1n/*'), path(h1_normal_tbi, stageAs: 'opt_h1ni/*'), path(h2_normal, stageAs: 'opt_h2n/*'), path(h2_normal_tbi, stageAs: 'opt_h2ni/*'), path(tumor_phased_vcf, stageAs: 'opt_tvcf/*'), path(normal_phased_vcf, stageAs: 'opt_nvcf/*'), path(cn_map, stageAs: 'opt_cn/*'), path(total_tumor, stageAs: 'opt_tot/*')

    output:
      tuple val(meta), path('*_methylation_table.csv'), emit: 'table'

    script:
    def has_h1n      = h1_normal.toString().tokenize('/').last() != 'NO_FILE'
    def has_h2n      = h2_normal.toString().tokenize('/').last() != 'NO_FILE'
    def has_tvcf     = tumor_phased_vcf.toString().tokenize('/').last() != 'NO_FILE'
    def has_nvcf     = normal_phased_vcf.toString().tokenize('/').last() != 'NO_FILE'
    def has_cn       = cn_map.toString().tokenize('/').last() != 'NO_FILE'
    def has_tot      = total_tumor.toString().tokenize('/').last() != 'NO_FILE'
    def has_normal   = has_h1n && has_h2n
    def mode         = has_normal ? 'matched' : 'tumour-only'
    def normal_args  = has_normal ? "--h1-normal ${h1_normal} --h2-normal ${h2_normal}" : ''
    def shared_frame = has_normal && !has_tvcf && has_nvcf
    def reorient     = has_normal && has_tvcf && has_nvcf
    def vcf_args     = shared_frame
        ? "--shared-phased-vcf ${normal_phased_vcf}"
        : (reorient ? "--tumor-vcf ${tumor_phased_vcf} --normal-vcf ${normal_phased_vcf}" : '')
    def cn_arg       = has_cn ? "--cn-map ${cn_map}" : ''
    def total_arg    = has_tot ? "--total-tumor ${total_tumor}" : ''
    """
    locate prepare-table from-bed \
        --analysis-mode ${mode} \
        --h1-tumor ${h1_tumor} \
        --h2-tumor ${h2_tumor} \
        ${normal_args} \
        ${total_arg} \
        ${vcf_args} \
        ${cn_arg} \
        --output ${meta.sampleID}_${meta.chr}_methylation_table.csv
    """
}
