#!/usr/bin/env bash
set -euo pipefail

if [[ $# != 2 ]]; then
    echo "Usage: $0 {host|dependencies|misconfig|secrets} REPORT_DIRECTORY" >&2
    exit 2
fi

scope=$1
report_dir=$2

umask 077
workdir=$(mktemp -d "$report_dir/.trivy-groups.XXXXXX")
trap 'rm -rf -- "$workdir"' EXIT

# Keep hashing the exact keys used by the prior publishers.
fingerprint_groups() {
    local key group hash
    while IFS= read -r -d '' key && IFS= read -r -d '' group; do
        hash=$(printf '%s' "$key" | sha256sum)
        printf '{"hash":"%s","group":%s}\n' "${hash%% *}" "$group"
    done
}

group_vulnerabilities() {
    local first second third output
    case "$scope" in
        host)
            first="$report_dir/trivy-photo-server.json"
            second="$report_dir/trivy-racknerd.json"
            third="$report_dir/trivy-proxmox.json"
            output="$report_dir/trivy-host-vulnerabilities.sarif"
            ;;
        dependencies)
            first="$report_dir/trivy-dependency-files.json"
            second=/dev/null
            third=/dev/null
            output="$report_dir/trivy-repository-dependencies.sarif"
            ;;
    esac

    jq -nj --arg scope "$scope" --slurpfile first "$first" --slurpfile second "$second" --slurpfile third "$third" '
      def nonempty_string: type == "string" and length > 0;

      def inventory($reports; $label):
        if ($reports | length) == 1 and $reports[0].SchemaVersion == 2 and ($reports[0].Results | type) == "array"
        then $reports[0]
        else error("Invalid Trivy inventory for \($label)")
        end;

      def occurrences($component; $file):
        .Type as $type
        | (.Vulnerabilities // [] | if type == "array" then .[] else error("Invalid vulnerability inventory") end)
        | if ([$type, .VulnerabilityID, .PkgName, .InstalledVersion, .FixedVersion] | all(nonempty_string))
            and (.Severity == "HIGH" or .Severity == "CRITICAL")
          then .
          else error("Incomplete or out-of-scope vulnerability record for \($component)")
          end
        | . as $advisory
        | if $scope == "host" then
            ([(.PkgIdentifier.PURL // "") | capture("[?&]arch=(?<arch>[^&#]+)") | .arch][0]) as $arch
            | {
                key: [$type, .PkgName, .VulnerabilityID],
                advisory: $advisory,
                instance: {
                  host: $component,
                  architecture: $arch,
                  installed: .InstalledVersion,
                  fixed: .FixedVersion
                }
              }
          else
            ([(.PkgIdentifier.PURL // "") | match("^pkg:[^/?#]+/[^@?#]+") | .string][0]
              // "\($type)/\(.PkgName)") as $identity
            | {
                key: [$identity, .VulnerabilityID],
                advisory: $advisory,
                instance: {text: "\($component): \(.InstalledVersion); fixed in \(.FixedVersion)", file: $file}
              }
          end;

      def host_occurrences($reports; $host):
        inventory($reports; $host)
        | if .Metadata.OS.Family != "debian" or
            ([.Results[] | select(.Class == "os-pkgs") | .Packages[]?] | length) == 0
          then error("No valid Debian package inventory received from \($host)")
          else .Results[] | select(.Class == "os-pkgs") | occurrences($host; null)
          end;

      def repository_occurrences:
        inventory($first; "repository dependency files")
        | if any(.Results[]; .Target == "uv.lock" and (.Packages | length) > 0)
          then .Results[] | occurrences(.Target; .Target)
          else error("Trivy did not inventory uv.lock")
          end;

      [if $scope == "host"
        then host_occurrences($first; "photo-server"),
             host_occurrences($second; "racknerd"),
             host_occurrences($third; "proxmox")
        else repository_occurrences
       end]
      | group_by(.key)
      | if length > 5000 then error("Vulnerability findings exceed the GitHub SARIF result limit") else . end
      | .[]
      | {
          key: .[0].key,
          advisory: (map(.advisory | select(.Severity == "CRITICAL"))[0] // .[0].advisory),
          instances: (map(.instance) |
            if $scope == "host" then unique_by([.host, .architecture, .installed, .fixed])
            else unique_by(.text)
            end)
        }
      | (.key | tojson), "\u0000", tojson, "\u0000"
    ' | fingerprint_groups >"$workdir/groups.jsonl"

    # The config file anchors the alert without a source line. CodeQL otherwise
    # hashes that line and warns when it differs from the stable group fingerprint.
    jq -s --arg scope "$scope" '
      def uri: split("/") | map(@uri) | join("/");
      def escape_link: gsub("\\["; "\\[") | gsub("\\]"; "\\]");

      def table_cell:
        gsub("[\r\n]+"; " ") | gsub("(?<char>[\\\\|\\[\\]_*~<>\u0060])"; "\\\(.char)");

      def host_help($vulnerability; $instances; $title; $description):
        ($vulnerability.PrimaryURL // "") as $link
        | (if $link == "" then "—"
           else "[\($vulnerability.VulnerabilityID | table_cell)](<\($link | gsub("[|]"; "%7C"))>)"
           end) as $advisory
        | {
            text: ([
              $title,
              "Severity \($vulnerability.Severity)",
              "",
              "Affected installations",
              ($instances[] |
                "\(.host)\(if .architecture then " (\(.architecture))" else "" end) | Installed version \(.installed) | Fixed version \(.fixed)")
            ] + (if $link == "" then [] else ["", $link] end) + ["", $description] | join("\n")),
            markdown: ([
              "**Vulnerability \($vulnerability.VulnerabilityID | table_cell)**",
              "",
              "| Severity | Package | Affected host | Architecture | Installed version | Fixed version | Advisory |",
              "| --- | --- | --- | --- | --- | --- | --- |",
              ($instances[] | [$vulnerability.Severity, $vulnerability.PkgName, .host,
                (.architecture // "—"), .installed, .fixed] | map(table_cell)
                | "| \(join(" | ")) | \($advisory) |"),
              "",
              $description
            ] | join("\n"))
          };

      (if $scope == "host" then "Trivy host vulnerabilities" else "Trivy repository dependencies" end) as $tool
      | (if $scope == "host" then "scanners/trivy/host-vulnerabilities.yaml" else "scanners/trivy/repository-dependencies.yaml" end) as $anchor
      | to_entries
      | map(
          .key as $index
          | .value
          | .group.advisory as $vulnerability
          | "\($vulnerability.VulnerabilityID) in \($vulnerability.PkgName)" as $title
          | (($vulnerability.Description // $vulnerability.Title // $title)[:1024]) as $description
          | (if $scope == "host"
            then "\($vulnerability.VulnerabilityID)/\($vulnerability.PkgName)/\(.hash[:12])"
            else "\($vulnerability.VulnerabilityID)/\(.hash[:16])"
            end) as $id
          | .group.instances as $instances
          | ($instances | map(.text) | join("\n")) as $details
          | {
              rule: ({
                id: $id,
                shortDescription: {text: $title},
                fullDescription: {text: $description},
                properties: {
                  tags: (["security", "vulnerability"] + if $scope == "host"
                    then ["host", $vulnerability.Severity] + ($instances | map(.host) | unique)
                    else []
                    end),
                  "security-severity": (if $vulnerability.Severity == "CRITICAL" then "9.5" else "8.0" end)
                }
              }
              + (if $scope == "host" then {help: host_help($vulnerability; $instances; $title; $description)}
                 elif $vulnerability.Description then {help: {text: $vulnerability.Description}}
                 else {} end)
              + (if $vulnerability.PrimaryURL then {helpUri: $vulnerability.PrimaryURL} else {} end)),
              result: ({
                ruleId: $id,
                ruleIndex: $index,
                level: "error",
                locations: [{physicalLocation: {artifactLocation: {uri: $anchor}}}],
                partialFingerprints: {primaryLocationLineHash: "\(.hash[:16]):1"}
              } + if $scope == "host" then {
                message: {text: $title}
              } else {
                message: {
                  text: "\($title)\n\n\($details)",
                  markdown: "\($title)\n\n\($instances | to_entries | map("- [\(.value.text | escape_link)](\(.key + 1))") | join("\n"))"
                },
                relatedLocations: ($instances | to_entries | map({
                  id: (.key + 1),
                  message: {text: .value.text},
                  physicalLocation: {artifactLocation: {uri: (.value.file | uri)}}
                }))
              } end)
            }
        )
      | {
          "$schema": "https://json.schemastore.org/sarif-2.1.0.json",
          version: "2.1.0",
          runs: [{
            tool: {driver: {name: $tool, rules: map(.rule)}},
            results: map(.result)
          }]
        }
    ' "$workdir/groups.jsonl" >"$workdir/report.sarif"
    if [[ "$scope" == host ]]; then
        # The upload action compresses compact JSON and adds run metadata before upload.
        # Reserve room for that metadata under GitHub's 10 MB gzip limit.
        local compressed_bytes
        compressed_bytes=$(jq -c . "$workdir/report.sarif" | gzip -cn | wc -c)
        compressed_bytes=${compressed_bytes//[[:space:]]/}
        if ((compressed_bytes > 9900000)); then
            echo "Host SARIF is too large to upload: $compressed_bytes gzip bytes (preflight limit: 9900000)." >&2
            return 1
        fi
        echo "Host SARIF size: $compressed_bytes gzip bytes."
    fi
    mv -f -- "$workdir/report.sarif" "$output"
}

group_misconfigurations() {
    local report="$report_dir/trivy-repository-misconfig.sarif"
    # Use a file-level anchor for the group and retain source lines in related locations.
    jq -j '
        def escape_link: gsub("\\["; "\\[") | gsub("\\]"; "\\]");
        def source_location:
            {artifactLocation: {uri: .artifactLocation.uri}, region};
        if .version != "2.1.0" or (.runs | length) != 1 or (.runs[0].results | type) != "array"
        then error("Expected one Trivy SARIF run with a results array")
        else .runs[0]
        end
        | .tool.driver.rules as $rules
        | .results | group_by(.ruleId)
        | if length > 5000 then error("Misconfiguration rules exceed the GitHub SARIF result limit") else . end
        | .[]
        | .[0] as $result
        | $rules[$result.ruleIndex] as $rule
        | if $rule.id != $result.ruleId or ($rule.shortDescription.text | type) != "string"
          then error("Invalid Trivy SARIF rule reference")
          else .
          end
        | [
            .[] as $detection
            | $detection.locations[]
            | {
                physicalLocation: (.physicalLocation | source_location),
                message: $detection.message
              }
          ] | group_by(.physicalLocation) | map(last)
        | to_entries
        | map(.value + {id: (.key + 1)}) as $locations
        | ($locations | map({
            id,
            path: "\(.physicalLocation.artifactLocation.uri):\(.physicalLocation.region.startLine)"
          })) as $paths
        | $rule.shortDescription.text as $title
        | $result.ruleId, "\u0000", ({
            ruleId: $result.ruleId,
            ruleIndex: $result.ruleIndex,
            level: $result.level,
            message: {
                text: "\($title)\n\n\($paths | map(.path) | join("\n"))",
                markdown: "\($title)\n\n\($paths | map("- [\(.path | escape_link)](\(.id))") | join("\n"))"
            },
            locations: [{
                physicalLocation: {
                    artifactLocation: {uri: "scanners/trivy/repository-misconfig.yaml"}
                }
            }],
            relatedLocations: $locations
          } | tojson), "\u0000"
    ' "$report" | fingerprint_groups >"$workdir/groups.jsonl"

    jq --slurpfile groups "$workdir/groups.jsonl" '
        .runs[0].results = ($groups | map(.group + {
            partialFingerprints: {primaryLocationLineHash: "\(.hash[:16]):1"}
        }))
        | del(.runs[0].originalUriBaseIds)
    ' "$report" >"$workdir/report.sarif"
    mv -f -- "$workdir/report.sarif" "$report"
}

deduplicate_secrets() {
    local report="$report_dir/trivy-repository-secrets.sarif"
    jq '
        if .version != "2.1.0" or (.runs | length) != 1 or (.runs[0].results | type) != "array"
        then error("Expected one Trivy SARIF run with a results array")
        else .
        end
        | .runs[0].results |= (to_entries | unique_by(.value) | sort_by(.key) | map(.value))
        | if (.runs[0].results | length) > 5000
          then error("Secret findings exceed the GitHub SARIF result limit")
          else .
          end
    ' "$report" >"$workdir/report.sarif"
    mv -f -- "$workdir/report.sarif" "$report"
}

case "$scope" in
    host | dependencies) group_vulnerabilities ;;
    misconfig) group_misconfigurations ;;
    secrets) deduplicate_secrets ;;
    *)
        echo "Unsupported Trivy report scope: $scope" >&2
        exit 2
        ;;
esac
