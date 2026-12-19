#!/usr/bin/env bash
# shellcheck disable=SC2034

if [[ -d "${HOME}/svn/docker" ]]; then
	margs=(
		-DinteractiveMode="false"
		-DarchetypeGroupId="org.apache.maven.archetypes"
		-DarchetypeArtifactId="maven-archetype-quickstart"
		-DarchetypeVersion="1.5 "
		-DgroupId="${MVN_GROUP_ID:-com.example.ops}"
		-DartifactId="${MVN_TOOL_NAME:-mytool}"
	)

	# shellcheck disable=SC2139
	alias mvn-init="mvn archetype:generate ${margs[*]}"
	unset margs
fi
