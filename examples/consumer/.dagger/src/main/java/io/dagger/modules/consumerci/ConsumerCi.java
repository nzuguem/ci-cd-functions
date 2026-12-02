package io.dagger.modules.consumerci;

import static io.dagger.client.Dagger.dag;

import io.dagger.client.Container;
import io.dagger.client.Directory;
import io.dagger.module.annotation.Default;
import io.dagger.module.annotation.DefaultPath;
import io.dagger.module.annotation.Function;
import io.dagger.module.annotation.Ignore;
import io.dagger.module.annotation.Object;
import java.util.List;

/**
 * CI of the example project, with the ci-cd-functions tasks.
 *
 * <p>The build runs in a ci-cd-functions stack image, which holds the tools and the tasks, so the
 * pipeline only calls {@code mise run maven:build}, exactly like the GitHub and GitLab jobs.
 *
 * <pre>
 * dagger call build stdout
 * dagger call build --goals "clean verify" stdout
 * dagger call target export --path target
 * </pre>
 */
@Object
public class ConsumerCi {
  private static final String WORKSPACE = "/workspace";

  /** Runs mise run maven:build in the ci-cd-functions jvm image */
  @Function
  public Container build(
      @DefaultPath(".") @Ignore({".dagger", "dagger.json", "target", ".git", ".mise"}) Directory source,
      @Default("verify") String goals,
      @Default("ghcr.io/nzuguem/ci-cd-functions/jvm:latest") String image) {
    return dag()
        .container()
        .from(image)
        // Maven repository kept between runs
        .withMountedCache("/root/.m2", dag().cacheVolume("consumer-ci-m2"))
        .withDirectory(WORKSPACE, source)
        .withWorkdir(WORKSPACE)
        // The project's mise.toml has its own git includes: ignore it so only
        // the image's tasks and tools are used
        .withEnvVariable("MISE_IGNORED_CONFIG_PATHS", WORKSPACE + "/mise.toml")
        .withExec(List.of("mise", "run", "maven:build", "--goals", goals));
  }

  /** The target/ folder produced by the build (dagger call target export --path target) */
  @Function
  public Directory target(
      @DefaultPath(".") @Ignore({".dagger", "dagger.json", "target", ".git", ".mise"}) Directory source,
      @Default("verify") String goals,
      @Default("ghcr.io/nzuguem/ci-cd-functions/jvm:latest") String image) {
    return build(source, goals, image).directory(WORKSPACE + "/target");
  }
}
