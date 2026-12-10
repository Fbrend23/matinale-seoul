#!/usr/bin/env bash
# Produit et dépose le brief du jour. Conçu pour tourner sans personne devant,
# depuis le cron d'un serveur allumé en permanence.
#
#   bin/brief-du-jour.sh
#
# POURQUOI UN SCRIPT ET PAS UNE LIGNE DE CRON. Une ligne de cron ne sait pas
# dire ce qu'elle a fait. Celui-ci journalise, échoue bruyamment, et se relit :
# le matin où le brief manque, c'est ici qu'on regarde.
#
# CE QU'IL SUPPOSE, et que l'installation doit fournir (voir
# docs/parution-sur-serveur.md) : Node ≥ 22, git, Claude Code authentifié, et un
# remote « origin » qui accepte le push.

set -euo pipefail

DEPOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$DEPOT"

mkdir -p logs
# Daté à SÉOUL, comme le brief lui-même et comme la commande que la
# documentation donne pour le relire. En UTC, le journal du 1er de chaque mois
# partait dans le fichier du mois PRÉCÉDENT, 7 h 30 à Séoul valant 22 h 30 UTC
# la veille, et « tail logs/brief-$(TZ=Asia/Seoul date +%Y-%m).log » ouvrait un
# fichier vide. Le matin précis où l'on cherche pourquoi le brief manque.
JOURNAL="logs/brief-$(TZ=Asia/Seoul date +%Y-%m).log"

# Depuis un terminal, on veut voir CE QUI SE PASSE autant que le journaliser :
# un script qui n'affiche rien à l'essai laisse croire qu'il n'a rien fait.
# Depuis le cron, personne ne regarde : tout va au journal, et lui seul.
if [ -t 1 ]; then
  echo "(journal : $DEPOT/$JOURNAL)"
  exec > >(tee -a "$JOURNAL") 2>&1
else
  exec >> "$JOURNAL" 2>&1
fi

# Le jour tel qu'il est à Séoul, jamais celui du serveur : c'est de là que le
# brief parle, et c'est ce que la garde de cohérence vérifiera.
JOUR=$(TZ=Asia/Seoul date +%F)
ATTENDU="inbox/brief-${JOUR}.json"

echo ""
echo "════════════════════════════════════════════════════════"
echo "$(date -u +%FT%TZ) UTC, brief du $JOUR (heure de Séoul)"

echec() {
  echo "ÉCHEC : $1"
  echo "Le brief du $JOUR n'a pas été déposé."
  exit 1
}

# Partir de l'état publié : le prompt et le schéma peuvent avoir changé depuis
# hier, et c'est la version du dépôt qui fait foi.
git fetch --quiet origin main || echec "git fetch impossible"
git checkout --quiet main
git reset --hard --quiet origin/main
# npm ci SEULEMENT si les dépendances ont bougé. Le temps gagné est négligeable
# et il faut le dire : npm ci prend 4 secondes ici, sur un run de douze minutes.
# CE QUI EST GAGNÉ EST AILLEURS : une réinstallation quotidienne met le registre
# npm sur le chemin critique de la parution. Son incident devient alors un matin
# sans brief, alors que node_modules était déjà bon. On retire une dépendance
# réseau dont on n'avait pas besoin, pas quatre secondes.
#
# L'empreinte vit DANS node_modules : effacer l'un efface l'autre, et le doute
# ne peut pas survivre à ce qu'il décrit.
EMPREINTE="node_modules/.empreinte-lock"
ATTENDUE=$(sha256sum package-lock.json | cut -d" " -f1)
if [ "$(cat "$EMPREINTE" 2>/dev/null)" = "$ATTENDUE" ]; then
  echo "dépendances inchangées, npm ci sauté"
else
  echo "package-lock.json a bougé (ou node_modules est absent) : npm ci"
  npm ci --silent || echec "npm ci"
  echo "$ATTENDUE" > "$EMPREINTE"
fi

# LA REPRISE. Une session Claude qui échoue (le 28 septembre 2026 : jeton
# OAuth expiré) laisse une veille complète derrière elle, pistes Gemini
# comprises. Relancer le service refaisait tout, et veille.mjs RÉÉCRIT le
# fichier : les pistes de sept sessions Gemini, un quart d'heure et une part
# du quota, partaient à la poubelle avant d'être refaites. Les deux scripts
# Gemini déposent leur section même en panne ; les deux titres présents,
# la veille du jour est allée au bout, et on passe directement à la session.
# Pour la refaire malgré tout : effacer veille/AAAA-MM-JJ.md.
VEILLE_DU_JOUR="veille/${JOUR}.md"
if grep -qx "## Pistes événements" "$VEILLE_DU_JOUR" 2>/dev/null \
  && grep -qx "## Pistes actualité" "$VEILLE_DU_JOUR" 2>/dev/null; then
  echo "reprise : $VEILLE_DU_JOUR est complète, veille et sessions Gemini sautées"
  REPRISE=1
else
  REPRISE=0
fi

if [ "$REPRISE" = 0 ]; then
# La veille AVANT la session : les flux RSS des rédactions connues et ce que le
# site a déjà publié, déposés dans veille/AAAA-MM-JJ.md pour que l'agent lise
# des titres au lieu de les chercher. C'est la recherche qui coûtait : chaque
# résultat restait dans le contexte et y était relu à chaque tour, au carré du
# nombre d'appels. Un flux en panne est un flux en moins, pas une matinée sans
# brief : le prompt prévoit l'absence du fichier, et l'agent cherche alors
# lui-même, avec un budget.
node scripts/veille.mjs --jour "$JOUR" || echo "veille indisponible : l'agent cherchera lui-même"

# LE REGISTRE DES POP-UPS, avant tout le reste : énuméré, pas cherché. L'index
# d'insideseoul.app liste ses fiches, chaque fiche porte un JSON-LD complet
# (dates, adresse en hangul, géo), et le script en soustrait ce que l'onglet
# tient déjà. Aucun modèle, et la couverture est entière là où une
# session Gemini échantillonnait : le 19 septembre 2026, quinze pop-ups en cours
# manquaient à l'onglet, tous de marques dont aucune rédaction ne parle.
#
# Trois ou quatre minutes depuis NEMONE PACE (25 septembre 2026) : ses fiches se
# lisent une à une, faute de quoi il répond 429, et seules les neuves et celles
# que veille/registres-lus.json a oubliées sont relues. Ce fichier perdu, les
# matins suivants en relisent trois cents chacun (NEMONE.plafond), sept minutes,
# jusqu'à l'avoir refait.
#
# AVANT recherche.mjs, et pas en parallèle, pour deux raisons : les deux
# écrivent dans le même fichier de veille, et recherche.mjs lit l'instantané du
# registre pour ne pas faire reproposer à Gemini ce qui vient d'être énuméré.
node scripts/popups.mjs --jour "$JOUR" || echo "registre des pop-ups indisponible : la recherche Gemini reste"

# Les événements AUSSI avant la session, mais par Gemini : les pop-ups et
# concerts de Séoul n'ont pas de flux, ils se cherchent, en coréen, et c'était
# le morceau qui restait cher dans la session Claude, seize appels pour deux
# événements. Antigravity CLI cherche sur l'abonnement Google, sans droit
# d'écriture (permissions du serveur, voir docs/parution-sur-serveur.md), et
# rend une liste que le script passe aux gardes du dépôt avant de l'ajouter à
# la veille. Gemini absent, muet ou hors quota : la veille le dit, et l'agent
# cherche lui-même, avec son budget.
#
# ET LA PRESSE QUE LES FLUX NE COUVRENT PAS, par Gemini aussi, en même temps :
# Chosun, JoongAng, Hankyoreh, KBS, Inven, ZDNet Korea, Visit Korea n'ont pas
# de flux dans config/flux.json, et la rubrique tourisme vivait sur les seules
# pages voyage du Korea Herald. Cinq sessions, une par rubrique, cherchent en
# coréen ce que l'anglais ne remonte pas, et leurs pistes, sondées et
# dédoublonnées contre la veille, s'y ajoutent. Les deux scripts tournent
# ensemble, l'abonnement le permet et la matinée n'attend pas ; le journal de
# l'actualité est recopié après celui de la recherche, pour qu'ils ne se
# mêlent pas. Chacun n'écrit dans la veille qu'une fois, à la fin.
#
# LE QUOTA, AVANT ET APRÈS. Le quota Google est commun à tout ce que Gemini
# fait le matin, sept sessions ici et les lots de la relecture plus bas, et il
# se consomme « en proportion du coût des tokens », sans autre chiffre. Un
# relevé avant la première session et un après la dernière, et la différence
# est ce que la matinée a coûté : la seule mesure qui vaille pour décider
# quoi couper le jour où il manque. Ne coûte rien (scripts/quota.mjs).
node scripts/quota.mjs
JOURNAL_ACTU=$(mktemp)
node scripts/actualite.mjs --jour "$JOUR" > "$JOURNAL_ACTU" 2>&1 &
PID_ACTU=$!
node scripts/recherche.mjs --jour "$JOUR" || echo "recherche indisponible : l'agent cherchera les événements lui-même"
wait "$PID_ACTU" || echo "veille actualité indisponible : l'agent composera avec les flux"
cat "$JOURNAL_ACTU"
rm -f "$JOURNAL_ACTU"
fi # REPRISE
# Les veilles passées ne servent à rien, mais elles diraient ce que l'agent a
# vu le matin où un brief manque : une semaine, puis on jette.
find veille \( -name '*.md' -o -name '*.json' \) -mtime +7 -delete 2>/dev/null || true

# La consigne est versionnée à côté : la modifier est un commit, relu, et non un
# réglage de cron que personne ne relit jamais.
CONSIGNE=$(cat prompts/consigne-serveur.txt)

# Le modèle est FIXÉ ET JOURNALISÉ. Sans --model, la session prend le défaut de
# la machine : le brief d'hier et celui de demain pourraient être écrits par deux
# modèles différents sans que rien ne le dise, et une baisse de qualité
# deviendrait impossible à rattacher à sa cause.
#
# D'où l'identifiant COMPLET, et non l'alias « sonnet ». L'alias suit la
# génération courante : le jour où Sonnet 6 sortira, il changera de modèle tout
# seul, sans commit, sans ligne de journal, exactement ce que le paragraphe
# ci-dessus dit vouloir empêcher. Le relever se fait ici, par un commit.
#   MATINALE_MODELE=claude-opus-5 bin/brief-du-jour.sh   pour en essayer un autre
MODELE="${MATINALE_MODELE:-claude-sonnet-5-5}"
echo "modèle : $MODELE"

# LES SOUS-AGENTS, sur un modèle plus léger. La session lance des agents
# « web-fetch » pour lire les articles (sept le 11 décembre 2026). Chacun
# repart à froid et écrit son propre cache : près de la moitié du coût de la
# session, alors que leur travail est d'extraire quelques faits d'une page.
# Même règle que ci-dessus : identifiant COMPLET et journalisé, jamais l'alias.
#   MATINALE_MODELE_SOUS_AGENTS=claude-sonnet-5-5 bin/brief-du-jour.sh   pour les remettre sur Sonnet
MODELE_SOUS_AGENTS="${MATINALE_MODELE_SOUS_AGENTS:-claude-haiku-5-5}"
export CLAUDE_CODE_SUBAGENT_MODEL="$MODELE_SOUS_AGENTS"
echo "modèle des sous-agents : $MODELE_SOUS_AGENTS"

# --allowedTools plutôt que --dangerously-skip-permissions : la liste dit
# exactement ce que l'agent peut faire. Un outil hors liste fait échouer la
# session au lieu de l'autoriser en silence, et « échouer » est ici le bon
# comportement, puisque personne ne regarde.
#
# PAS DE GIT DANS LA LISTE. La session dépose le fichier dans inbox/ et le
# contrôle ; c'est ce script qui commite et pousse, après la relecture
# (ci-dessous). L'agent qui rédige n'a donc plus les moyens de publier, ni
# de toucher au dépôt autrement que par ce fichier, ce qui est exactement
# ce qu'on voulait dire en lui interdisant .github/.
#
# timeout : sans lui, une session qui s'enlise tiendrait la place jusqu'au
# lendemain, et le cron suivant trouverait un dépôt à moitié modifié.
timeout 25m claude -p "$CONSIGNE" \
  --model "$MODELE" \
  --permission-mode acceptEdits \
  --allowedTools "Bash(npm *)" "Bash(node *)" Read Write Edit Glob Grep WebSearch WebFetch \
  || echec "la session Claude Code s'est terminée en erreur (ou a dépassé 25 minutes)"

# Rien déposé : l'agent a refusé de publier, et son compte rendu, plus haut,
# dit pourquoi. Ce n'est pas forcément une panne.
if [ ! -f "$ATTENDU" ]; then
  echo "Rien n'a été déposé dans inbox/. Ce n'est pas forcément une panne :"
  echo "  · l'agent refuse de publier un brief dont il n'a pu vérifier les sources ;"
  echo "  · le contrôle avant vol a recalé son brouillon."
  echo "La raison exacte est plus haut dans ce journal."
  exit 1
fi

# LA RELECTURE, avant le commit, par lots : une session Gemini par rubrique
# pourvue et une pour les événements, en parallèle ; le script télécharge les
# sources, chacune confronte le résumé à la page, corrige le français, et
# rend son lot ; le script recompose le brief, vérifie qu'il n'a fait que
# relire, ni item ajouté ni adresse changée, et repasse le contrôle avant
# vol ; le fichier d'inbox/ n'est remplacé que si tout passe
# (scripts/lib/relecture.mjs dit pourquoi et jusqu'où). Gemini muet, lot en
# panne ou relecture refusée : le brief de la session part tel quel, il a
# déjà passé le contrôle. Le rapport est dans veille/relecture/.
node scripts/relecture.mjs --jour "$JOUR" || echo "relecture indisponible ou refusée : le brief de la session part tel quel"

# Le second relevé : ce qui reste après la dernière session Gemini.
node scripts/quota.mjs

# LE CONTRÔLE, UNE DERNIÈRE FOIS, PAR CE SCRIPT. La session dit l'avoir
# passé, la relecture le rejoue sur ce qu'elle rend ; mais c'est ce script
# qui commite, et il ne commite que ce qu'il a vu passer. Un brief recalé
# ici reste dans inbox/, non commité, et la matinée est sans brief plutôt
# qu'avec un brief faux.
node scripts/preflight.mjs "$ATTENDU" || echec "le contrôle avant vol recale $ATTENDU : rien n'est commité"

# Le commit, et rien que ce fichier : le reste de la copie de travail, la
# veille, les rapports, n'est pas versionné, et un fichier de plus dans le
# commit serait un fichier que l'agent aurait écrit sans qu'on le lui demande.
git add "$ATTENDU"
git commit --quiet -m "feat(Brief) Brief du $JOUR" || echec "git commit"
git push --quiet origin main || echec "git push : le brief est commité en local, pas sur origin"

# La seule preuve qui vaille : le fichier est-il sur origin ?
# Le push a dit oui ; on le relit quand même, c'est ce que le matin sans
# brief demandera en premier.
git fetch --quiet origin main
if git ls-tree --name-only origin/main inbox/ | grep -qx "$ATTENDU"; then
  echo "OK : $ATTENDU poussé ($(git rev-parse --short origin/main))"
  echo "La suite appartient à GitHub Actions : gardes, CMS, build, déploiement."
else
  echo "Le push a répondu, mais $ATTENDU n'est pas sur origin/main."
  exit 1
fi
