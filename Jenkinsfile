pipeline {
    agent any
    options { skipDefaultCheckout() }
    parameters {
        string(name: 'CANDIDATE_DIGEST', defaultValue: '',
               description: 'Digest to promote. Empty: the image built by this run.')
        booleanParam(name: 'RUN_GITOPS_LOCAL_SIMULATION', defaultValue: false,
                     description: 'Run the explicitly local-process GitOps simulation after image checks.')
    }

    stages {
        stage('Checkout') {
            steps { checkout scm }
        }
        stage('Verify') {
            steps { bat 'mvn -B clean verify' }
            post {
                always {
                    junit allowEmptyResults: true,
                          testResults: 'target/surefire-reports/TEST-*.xml, target/failsafe-reports/TEST-*.xml'
                }
            }
        }
        stage('Image') {
            steps { powershell './ci/image.ps1' }
        }
        stage('Check digest') {
            steps { powershell './ci/verify.ps1' }
        }
        stage('GitOps local-process simulation') {
            when { expression { params.RUN_GITOPS_LOCAL_SIMULATION } }
            steps { powershell './ci/gitops.ps1 -Mode Demo' }
        }
    }
    post {
        always {
            archiveArtifacts allowEmptyArchive: true,
                             artifacts: 'target/provenance.json, target/bom.json, docs/reports/chantier-04/*.jsonl, docs/reports/chantier-04/*.log'
        }
    }
}
