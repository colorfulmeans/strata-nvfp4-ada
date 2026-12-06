# strata-nvfp4-ada + the UNCENSORED environment variable.
#
# Base: the image built from sergqwer/strata-nvfp4 commit 4442f2d53762e06f116fc7bf29d2ed25aef021b6
# (Strata 0.2.15, engine 0.1.61, CUDA 13, sm_89), pinned by digest so a rebuild never stacks on itself.
FROM ghcr.io/colorfulmeans/strata-nvfp4-ada@sha256:7878d3d76c6272ff80f81a2ec4619d571142bab67ef9b06eb7b0ca83f8b05f39

COPY uncensored-entry.sh /opt/strata/uncensored-entry.sh

# setup.py asks "Disable censorship?" with the default "n"; under --yes (how the container runs it)
# that default is the answer. Make the default follow UNCENSORED. The greps fail the build if the
# line is not there (a different base) or was not changed.
RUN chmod 755 /opt/strata/uncensored-entry.sh \
 && grep -q 'ask("Disable censorship?", \["y", "n"\], "n", a.yes)' /opt/strata/terminal/setup.py \
 && sed -i 's|ask("Disable censorship?", \["y", "n"\], "n", a.yes)|ask("Disable censorship?", ["y", "n"], ("y" if os.environ.get("UNCENSORED", "").strip().lower() in ("on", "1", "true", "yes") else "n"), a.yes)|' /opt/strata/terminal/setup.py \
 && grep -q 'os.environ.get("UNCENSORED"' /opt/strata/terminal/setup.py

LABEL org.opencontainers.image.source="https://github.com/colorfulmeans/strata-nvfp4-ada"

ENTRYPOINT ["/usr/bin/tini", "--", "/opt/strata/uncensored-entry.sh"]
CMD ["run"]
