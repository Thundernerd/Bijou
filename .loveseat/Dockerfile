# Loveseat builds this on its worker image for every Run of Bijou's Work Items. It reads it from the
# default branch only (see AGENTS.md). It adds Flutter and unzip, so Builders can run flutter analyze
# and flutter test, and scripts/capture.sh starts at once instead of fetching Flutter on every Showcase.
# Keep FLUTTER_VERSION equal to FLUTTER_VERSION in .github/workflows/test.yml. When they differ,
# scripts/capture.sh fetches the right version itself, just more slowly.
# Each download is best-effort: a failed build would stop every Run of the Project, while an image
# without Flutter still works, because scripts/capture.sh then fetches Flutter itself.
ARG LOVESEAT_WORKER
FROM ${LOVESEAT_WORKER}
ARG FLUTTER_VERSION=3.47.1
USER root
RUN (apt-get update && apt-get install -y --no-install-recommends unzip xz-utils \
      && rm -rf /var/lib/apt/lists/*) \
    || echo "bijou: apt-get failed; unzip left out (capture.sh fetches Debian's)"
RUN install -d -o worker -g worker /opt/flutter
# Flutter writes into its own folder when it runs, so the worker must own it.
USER worker
ENV PATH=/opt/flutter/bin:${PATH}
RUN ( git -c advice.detachedHead=false clone --quiet --depth 1 --branch "${FLUTTER_VERSION}" \
        https://github.com/flutter/flutter.git /opt/flutter \
      && flutter --suppress-analytics --version ) \
    || { echo "bijou: Flutter ${FLUTTER_VERSION} not installed; capture.sh will fetch it"; \
         find /opt/flutter -mindepth 1 -delete; }
# Downloads the engine files flutter test needs. If it fails, they download in the Run instead.
RUN ( flutter create --quiet /tmp/bijou_warm && cd /tmp/bijou_warm && flutter test ) \
    || echo "bijou: warm-up skipped"; rm -rf /tmp/bijou_warm
