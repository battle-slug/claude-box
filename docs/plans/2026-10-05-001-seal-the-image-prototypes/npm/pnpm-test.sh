#!/bin/bash
set -u
S="${S:?set S to a work dir that holds foo-1.0.0.tgz}"
export MARK="$S/mark" HOME="$S/home"
PNPM_SPEC="${1:-pnpm@10}"
D="$S/pn-${PNPM_SPEC//[@\/]/_}"
rm -rf "$D"; mkdir -p "$D"; cd "$D" || exit 1
cat > package.json <<EOF
{"name":"pn","version":"1.0.0","scripts":{"prepare":"echo PREPARE-RAN >> \$MARK","pretest":"echo PRETEST-RAN >> \$MARK","test":"echo TEST-RAN >> \$MARK"},"dependencies":{"foo":"file:$S/foo-1.0.0.tgz"}}
EOF
p() { npx --yes --package="$PNPM_SPEC" pnpm "$@"; }
marks() { echo "marks: [$(tr '\n' ' ' <"$MARK")]"; }
echo "== pnpm version: $(p --version)"
echo "== config get ignore-scripts under env=true: $(NPM_CONFIG_IGNORE_SCRIPTS=true p config get ignore-scripts 2>&1)"
echo "== config get ignore-scripts under lowercase env: $(npm_config_ignore_scripts=true p config get ignore-scripts 2>&1)"
echo "== install under env=true"; : > "$MARK"; NPM_CONFIG_IGNORE_SCRIPTS=true p install --reporter=silent 2>&1 | tail -3; marks
echo "== install without env (approve-builds gate)"; rm -rf node_modules; : > "$MARK"; p install 2>&1 | grep -i -E "ignored|approve|warn|prepare" ; marks
echo "== pnpm test under env=true"; : > "$MARK"; NPM_CONFIG_IGNORE_SCRIPTS=true p test >/dev/null 2>&1; marks
echo "== rebuild foo (unapproved), env=false"; : > "$MARK"; NPM_CONFIG_IGNORE_SCRIPTS=false p rebuild foo 2>&1 | tail -3; marks
echo "== approve via pnpm-workspace.yaml, rebuild foo env=false"; printf 'onlyBuiltDependencies:\n  - foo\n' > pnpm-workspace.yaml; : > "$MARK"; NPM_CONFIG_IGNORE_SCRIPTS=false p rebuild foo 2>&1 | tail -3; marks
echo "== approved, rebuild foo under env=true"; : > "$MARK"; NPM_CONFIG_IGNORE_SCRIPTS=true p rebuild foo 2>&1 | tail -2; marks
echo "== approved, install under env=true"; rm -rf node_modules; : > "$MARK"; NPM_CONFIG_IGNORE_SCRIPTS=true p install --reporter=silent 2>&1 | tail -2; marks
echo "== approved, install env=false"; rm -rf node_modules; : > "$MARK"; NPM_CONFIG_IGNORE_SCRIPTS=false p install --reporter=silent 2>&1 | tail -2; marks
echo "== approved, install env=true with --ignore-scripts=false flag"; rm -rf node_modules; : > "$MARK"; NPM_CONFIG_IGNORE_SCRIPTS=true p install --reporter=silent --ignore-scripts=false 2>&1 | tail -2; marks
