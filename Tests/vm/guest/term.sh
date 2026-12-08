# term.sh: a Terminal at ~/lens/marktest showing `ls` + `find docs -type f` (source after g.sh). Usage: term_setup
term_setup() {
  M=~/lens/marktest
  mkdir -p $M/docs/review
  for f in Makefile README.md PRODUCT.pdf PRODUCT.png docs/SHOWCASE.pdf docs/SHOWCASE.png docs/review/AUDIT.pdf; do [ -f $M/$f ] || echo "$f $RANDOM" > $M/$f; done
  pkill -x Terminal; sleep 1
  mkdir -p ~/lens/zdot
  printf "PROMPT='%%~ ❯ '\ncd %s\nclear\n" "$M" > ~/lens/zdot/.zshrc
  printf '#!/bin/zsh\nexport ZDOTDIR=%s/lens/zdot\nexec zsh -i\n' "$HOME" > ~/lens/marktest.command; chmod +x ~/lens/marktest.command
  open -a Terminal ~/lens/marktest.command; sleep 3
  ~/lens/bin/typekeys $'ls\n'; sleep 0.6
  ~/lens/bin/typekeys $'find docs -type f\n'; sleep 1.2
}
