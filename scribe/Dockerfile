# Scribe Document Server overlay.
#
# Layers the Twake Scribe plugin of Twake Drive (sdkjs-plugins/twake-scribe) onto
# a base Document Server image. The plugin runs on the stock editor API: no sdkjs
# is replaced.
#
# The build context (plugins/twake-scribe/) is assembled by build-scribe.sh, or by
# ../euro-office/build.sh, which adds the plugin bootstrap files (plugins/v1/), and
# the stylesheets of the main editors (apps/) with a COPY of them at the end of its
# copy of this Dockerfile; every folder of plugins/ is copied into the plugin
# directory.
# ../elixiroffice/build.sh adds one more COPY after this file's, for its patched
# editor API script.
# BASE_IMAGE selects the foundation: point it at stock
# onlyoffice/documentserver:9.4.0.1 or at the analytics-free image from this repo.
# PLUGIN_DIR is the plugin directory of the base: OnlyOffice's by default, set it
# for a Document Server that keeps its plugins elsewhere, such as Euro-Office or
# ElixirOffice.

ARG BASE_IMAGE=onlyoffice/documentserver:9.4.0.1
FROM ${BASE_IMAGE}
ARG PLUGIN_DIR=/var/www/onlyoffice/documentserver/sdkjs-plugins

# The Document Server finds a plugin in its folder alone, with no registration
# step.
COPY plugins/ ${PLUGIN_DIR}/
