#!/usr/bin/env bash
# The rename from Forever Auctionator Ledger (FAL) to Auctionator Goblin (AGB), AGB-709, as a codemod. It renames
# tracked paths, then rewrites tracked text files. Run it from anywhere in a checkout; it is idempotent. A branch made
# before the rename moves over in three steps, so only lines both sides changed by hand conflict:
#   git merge "$(git log -1 --format=%H --grep='^Run scripts/rename-agb.sh$' origin/next)^"   # next just before
#   git show origin/next:scripts/rename-agb.sh | bash && git add -A && git commit -m "Run scripts/rename-agb.sh"
#   git merge -X ours "$(git log -1 --format=%H --grep='^Run scripts/rename-agb.sh$' origin/next)" && git merge origin/next
#
#   ForeverAuctionatorLedger -> AuctionatorGoblin     Forever Auctionator Ledger -> Auctionator Goblin
#   forever-auctionator-ledger -> auctionator-goblin  AHLEDGER_* -> AGB_*       FALEDGER -> AGB
#   FAL, FAL_*, FALWindow, FAL-n -> AGB...            fal, /fal, fal_local, falBadge, fal-n -> agb...
#   FalNodeTip -> AgbNodeTip                          ahlprobe, AHLPROBE, AHLP -> agbprobe, AGBPROBE, AGBP
#
# Left alone: words that only contain the letters (false, fallback, FALLBACK, Westfall), CHANGELOG.md (released
# history; the What's new table built from it is written again from it), this script, the code that moves the old saves and key bindings
# (Source/Core/Rename.lua, tests/rename.lua), the stub ForeverAuctionatorLedger folder that carries the old saves,
# the rename's own changelog fragment (changes/agb-709-*.md) and any line holding the marker "rename-agb: keep".
#
# Usage: scripts/rename-agb.sh [-n]    -n: print what would change, change nothing
set -euo pipefail
cd "$(git rev-parse --show-toplevel)"
DRY=${1:-}

perl -e '
use strict; use warnings;
my $dry = ($ARGV[0] // "") eq "-n";

sub T {
  local $_ = shift;
  s/ForeverAuctionatorLedger/AuctionatorGoblin/g;
  s/Forever Auctionator Ledger/Auctionator Goblin/g;
  s/forever-auctionator-ledger/auctionator-goblin/g;
  s/(?<![A-Za-z0-9])AHLEDGER_/AGB_/g;
  s/(?<![A-Za-z0-9])FALEDGER/AGB/g;
  s/(?:(?<![A-Za-z0-9])|(?<=\|c[0-9a-fA-F]{8}))FAL(?!L|SE\b)/AGB/g;
  s/(?<![A-Za-z0-9])fal(?![a-z])/agb/g;
  s/(?<![A-Za-z0-9])Fal(?=[A-Z])/Agb/g;
  s/ahlprobe/agbprobe/g;
  s/AHLPROBE/AGBPROBE/g;
  s/(?<![A-Za-z0-9])AHLP(?![A-Za-z0-9])/AGBP/g;
  return $_;
}

# The stub folder exists only after the rename (no Source/ in it); before, ForeverAuctionatorLedger/ is the add-on.
my $stub = !-d "ForeverAuctionatorLedger/Source";
sub keep_path { my $p = shift; return $stub && $p =~ m{^ForeverAuctionatorLedger/} }
sub keep_text {
  my $p = shift;
  return 1 if keep_path($p);
  return 1 if $p eq "CHANGELOG.md" || $p eq "scripts/rename-agb.sh" || $p eq "tests/rename.lua";
  return 1 if $p =~ m{^changes/agb-709-};
  return 1 if $p =~ m{^(?:ForeverAuctionatorLedger|AuctionatorGoblin)/Source/Core/(?:WhatsNew|Rename)\.lua$};
  return 0;
}

my @files = do { local $/ = "\0"; open(my $g, "-|", "git", "ls-files", "-z") or die; map { chomp; $_ } <$g> };

# Paths first.
my %moved;
for my $p (@files) {
  next if keep_path($p);
  my $q = T($p);
  next if $q eq $p;
  die "rename-agb: $q already exists (from $p)\n" if -e $q;
  print "mv $p -> $q\n";
  $moved{$p} = $q;
  next if $dry;
  (my $dir = $q) =~ s{/[^/]*$}{};
  system("mkdir", "-p", $dir) == 0 or die if $dir ne $q;
  system("git", "mv", "-k", $p, $q) == 0 or die "git mv $p failed\n";
}
# git mv leaves the emptied folders behind.
for my $p (keys %moved) {
  next if $dry;
  (my $dir = $p) =~ s{/[^/]*$}{};
  while ($dir ne $p && $dir ne "" && rmdir($dir)) { last unless $dir =~ s{/[^/]*$}{} }
}

# Then text.
my $changed = 0;
for my $p (@files) {
  my $f = $moved{$p} // $p;
  next if keep_text($f) || keep_text($p);
  $f = $p if $dry;
  next unless -f $f && !-l $f && -T $f;
  open(my $in, "<:raw", $f) or die "$f: $!";
  my @lines = <$in>;
  close $in;
  my $dirty = 0;
  # A .toc line takes no comment: the OptionalDeps of the add-on names the stub folder on purpose.
  my $toc = ($moved{$p} // $p) =~ m{(^|/)AuctionatorGoblin\.toc$};
  for (@lines) {
    next if /rename-agb: keep/ || ($toc && /^## OptionalDeps:/);
    my $t = T($_);
    if ($t ne $_) { $_ = $t; $dirty = 1 }
  }
  next unless $dirty;
  $changed++;
  if ($dry) { print "edit $f\n"; next }
  open(my $out, ">:raw", $f) or die "$f: $!";
  print $out @lines;
  close $out;
}
printf "rename-agb: %d paths moved, %d files edited%s\n", scalar(keys %moved), $changed, $dry ? " (dry run)" : "";
' -- "$DRY"

# The What's new table keeps its released text but is generated code: write it again, under the new global.
w=AuctionatorGoblin/Source/Core/WhatsNew.lua
if [ "$DRY" != -n ] && [ -f "$w" ] && [ -f CHANGELOG.md ]; then scripts/changelog.sh whatsnew > "$w"; fi
