pipeline {
    agent any
    options { skipDefaultCheckout() }

    stages {
        stage('Checkout') {
            steps { checkout scm }
        }
        stage('Verify') {
            steps {
                script {
                    if (isUnix()) { sh 'mvn -B clean verify' }
                    else { bat 'mvn -B clean verify' }
                }
            }
            post {
                always {
                    junit allowEmptyResults: true,
                          testResults: 'target/surefire-reports/TEST-*.xml, target/failsafe-reports/TEST-*.xml'
                }
            }
        }
        stage('Delivery (placeholder)') {
            steps { echo 'Reached only if verification passed' }
        }
    }
}
