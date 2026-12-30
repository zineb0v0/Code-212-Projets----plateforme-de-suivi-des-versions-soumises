FROM eclipse-temurin:17-jre
WORKDIR /app
COPY target/projets-1.0.0.jar app.jar
COPY target/lib lib
USER 1000
EXPOSE 8080
ENTRYPOINT ["java", "-jar", "app.jar"]