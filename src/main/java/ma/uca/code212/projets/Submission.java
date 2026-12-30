package ma.uca.code212.projets;

public record Submission(long id, String project, String commitSha, Status status,
                         Integer buildNumber, String imageDigest) {}
