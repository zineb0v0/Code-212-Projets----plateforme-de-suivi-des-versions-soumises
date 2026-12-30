CREATE TABLE submission (
    id            BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    project       VARCHAR(100) NOT NULL,
    commit_sha    CHAR(40)     NOT NULL CHECK (commit_sha ~ '^[0-9a-f]{40}$'),
    status        VARCHAR(20)  NOT NULL CHECK (status IN
                  ('VERIFYING','TO_FIX','VERIFIED','DEPLOYING','READY','DEPLOY_FAILED')),
    build_number  INTEGER      CHECK (build_number > 0),
    image_digest  VARCHAR(71)  CHECK (image_digest ~ '^sha256:[0-9a-f]{64}$'),
    CONSTRAINT uq_submission_project_commit UNIQUE (project, commit_sha)
);
