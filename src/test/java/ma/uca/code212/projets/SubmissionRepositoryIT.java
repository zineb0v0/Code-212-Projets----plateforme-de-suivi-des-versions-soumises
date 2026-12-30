package ma.uca.code212.projets;

import static org.junit.jupiter.api.Assertions.*;

import java.sql.SQLException;
import org.flywaydb.core.Flyway;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.postgresql.ds.PGSimpleDataSource;
import org.testcontainers.containers.PostgreSQLContainer;
import org.testcontainers.junit.jupiter.Container;
import org.testcontainers.junit.jupiter.Testcontainers;

@Testcontainers
class SubmissionRepositoryIT {
    @Container
    static final PostgreSQLContainer<?> POSTGRES = new PostgreSQLContainer<>("postgres:16-alpine");

    private static final String V1 = "a".repeat(40);
    private static final String V2 = "b".repeat(40);
    private SubmissionRepository repository;

    @BeforeEach
    void freshSchema() {
        var dataSource = new PGSimpleDataSource();
        dataSource.setUrl(POSTGRES.getJdbcUrl());
        dataSource.setUser(POSTGRES.getUsername());
        dataSource.setPassword(POSTGRES.getPassword());
        var flyway = Flyway.configure().dataSource(dataSource).cleanDisabled(false).load();
        flyway.clean();
        flyway.migrate();
        repository = new SubmissionRepository(dataSource);
    }

    @Test
    void keepsV1AndV2Separately() throws SQLException {
        var first = repository.submit("demo", V1);
        repository.recordBuildResult(first.id(), V1, 1, false);
        var second = repository.submit("demo", V2);
        repository.recordBuildResult(second.id(), V2, 2, true);

        assertEquals(Status.TO_FIX, repository.findById(first.id()).orElseThrow().status());
        assertEquals(Status.VERIFIED, repository.findById(second.id()).orElseThrow().status());
    }

    @Test
    void refusesSameProjectAndRevisionTwice() throws SQLException {
        repository.submit("demo", V1);
        var error = assertThrows(SQLException.class, () -> repository.submit("demo", V1));
        assertEquals("23505", error.getSQLState());
    }

    @Test
    void rejectsBuildOfAnotherSha() throws SQLException {
        var submission = repository.submit("demo", V1);
        assertThrows(IllegalArgumentException.class,
            () -> repository.recordBuildResult(submission.id(), V2, 1, true));
        assertEquals(submission, repository.findById(submission.id()).orElseThrow());
    }

    @Test
    void acceptsRepetitionOfTheSameResult() throws SQLException {
        var submission = repository.submit("demo", V1);
        var first = repository.recordBuildResult(submission.id(), V1, 1, true);
        var repeated = repository.recordBuildResult(submission.id(), V1, 1, true);
        assertEquals(first, repeated);
    }

    @Test
    void refusesContradictoryResult() throws SQLException {
        var submission = repository.submit("demo", V1);
        repository.recordBuildResult(submission.id(), V1, 1, false);
        assertThrows(IllegalStateException.class,
            () -> repository.recordBuildResult(submission.id(), V1, 1, true));
    }
}
