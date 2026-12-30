package ma.uca.code212.projets;

import static org.junit.jupiter.api.Assertions.assertEquals;

import au.com.dius.pact.consumer.MockServer;
import au.com.dius.pact.consumer.dsl.PactDslJsonBody;
import au.com.dius.pact.consumer.dsl.PactDslWithProvider;
import au.com.dius.pact.consumer.junit5.PactConsumerTestExt;
import au.com.dius.pact.consumer.junit5.PactTestFor;
import au.com.dius.pact.core.model.PactSpecVersion;
import au.com.dius.pact.core.model.RequestResponsePact;
import au.com.dius.pact.core.model.annotations.Pact;
import java.util.Map;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;

@ExtendWith(PactConsumerTestExt.class)
@PactTestFor(providerName = "build-service", pactVersion = PactSpecVersion.V3)
class BuildConsumerContractTest {
    @Pact(consumer = "code212-projets")
    RequestResponsePact buildResult(PactDslWithProvider builder) {
        return builder
                .given("build 7 exists")
                .uponReceiving("a request for the result of build 7")
                .path("/builds/7")
                .method("GET")
                .willRespondWith()
                .status(200)
                .headers(Map.of("Content-Type", "application/json"))
                .body(new PactDslJsonBody()
                        .stringMatcher("commit", "[0-9a-f]{40}", "a".repeat(40))
                        .integerType("buildNumber", 7)
                        .booleanType("passed", true))
                .toPact();
    }

    @Test
    void readsTheBuildResult(MockServer server) throws Exception {
        var result = new BuildClient(server.getUrl()).fetch(7);
        assertEquals(new BuildResult("a".repeat(40), 7, true), result);
    }
}