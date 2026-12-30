pipeline {
    agent any
    options { skipDefaultCheckout() }
    parameters {
        string(name: 'CANDIDATE_DIGEST', defaultValue: '',
               description: 'Digest to promote. Empty: the image built by this run.')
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
        stage('Delivery (placeholder)') {
            steps { echo 'Promotion allowed' }
        }
    }
    post {
        always {
            archiveArtifacts allowEmptyArchive: true,
                             artifacts: 'target/provenance.json, target/bom.json'
        }
    }
}