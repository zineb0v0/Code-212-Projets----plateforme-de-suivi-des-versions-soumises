package ma.uca.code212.projets;

import java.sql.Connection;
import java.sql.ResultSet;
import java.sql.SQLException;
import java.util.Optional;
import javax.sql.DataSource;

public final class SubmissionRepository {
    private static final String COLUMNS =
        "id, project, commit_sha, status, build_number, image_digest";
    private final DataSource dataSource;

    public SubmissionRepository(DataSource dataSource) {
        this.dataSource = dataSource;
    }

    public Submission submit(String project, String commitSha) throws SQLException {
        var sql = "INSERT INTO submission (project, commit_sha, status) "
            + "VALUES (?, ?, 'VERIFYING') RETURNING " + COLUMNS;
        try (var connection = dataSource.getConnection();
             var statement = connection.prepareStatement(sql)) {
            statement.setString(1, project);
            statement.setString(2, commitSha);
            try (var row = statement.executeQuery()) {
                row.next();
                return map(row);
            }
        }
    }

    public Optional<Submission> findById(long id) throws SQLException {
        try (var connection = dataSource.getConnection()) {
            return find(connection, id);
        }
    }

    /** Repeating an identical result is accepted; a different SHA or a contradiction is not. */
    public Submission recordBuildResult(long id, String commitSha, int buildNumber, boolean passed)
            throws SQLException {
        var update = "UPDATE submission SET status = ?, build_number = ? "
            + "WHERE id = ? AND commit_sha = ? AND status = 'VERIFYING'";
        try (var connection = dataSource.getConnection()) {
            var target = passed ? Status.VERIFIED : Status.TO_FIX;
            int changed;
            try (var statement = connection.prepareStatement(update)) {
                statement.setString(1, target.name());
                statement.setInt(2, buildNumber);
                statement.setLong(3, id);
                statement.setString(4, commitSha);
                changed = statement.executeUpdate();
            }
            var current = find(connection, id)
                .orElseThrow(() -> new IllegalArgumentException("Unknown submission " + id));
            if (changed == 1) {
                return current;
            }
            if (!current.commitSha().equals(commitSha)) {
                throw new IllegalArgumentException("Build result is for another commit");
            }
            boolean samePassed = current.status() != Status.TO_FIX;
            if (Integer.valueOf(buildNumber).equals(current.buildNumber()) && samePassed == passed) {
                return current;
            }
            throw new IllegalStateException("A different result is already recorded");
        }
    }

    private Optional<Submission> find(Connection connection, long id) throws SQLException {
        var sql = "SELECT " + COLUMNS + " FROM submission WHERE id = ?";
        try (var statement = connection.prepareStatement(sql)) {
            statement.setLong(1, id);
            try (var row = statement.executeQuery()) {
                return row.next() ? Optional.of(map(row)) : Optional.empty();
            }
        }
    }

    private static Submission map(ResultSet row) throws SQLException {
        return new Submission(row.getLong("id"), row.getString("project"),
            row.getString("commit_sha"), Status.valueOf(row.getString("status")),
            row.getObject("build_number", Integer.class), row.getString("image_digest"));
    }
}
