<p align="center"><img src="Packaging/icons/01-viseur-512.png" width="128" alt="Icône VocalAI"></p>

<h1 align="center">VocalAI</h1>

<p align="center"><strong>Pointez. Écoutez. En français.</strong><br>
Un lecteur d'écran pour macOS qui décrit à voix haute ce qui se trouve sous votre curseur.</p>

<p align="center">
  <a href="https://github.com/vspatrick/VocalAI/releases/latest">Télécharger</a> ·
  <a href="#utilisation">Utilisation</a> ·
  <a href="#compiler">Compiler</a> ·
  <a href="LICENSE">MIT</a>
</p>

---

Maintenez **⌃⌥**, promenez la souris : le paragraphe est lu, le bouton est nommé
avec son état, l'image est décrite. Relâchez, ça s'arrête. Pas de fenêtre, pas de
copier-coller, pas de cloud.

> L'app est née pour mon père, malvoyant : elle lui permet d'entendre ce qu'il ne
> peut plus lire à l'écran.

## Ce que ça donne

| Vous pointez… | Vous entendez |
|---|---|
| un paragraphe | le texte, lu tel quel |
| un bouton | « Bouton « Enregistrer ». » — et son effet s'il est documenté |
| une case à cocher | « Case à cocher « Sons », cochée. » |
| un graphique | une description en deux phrases, générée localement |
| une fenêtre | « Fenêtre « Réglages » de Safari. On y trouve un bouton… » |

## Pourquoi celui-ci

- **Instantané là où ça compte** — texte et contrôles sortent de l'arbre
  d'accessibilité en quelques dizaines de millisecondes, sans modèle.
- **Tout reste sur le Mac** — capture, OCR, compréhension et voix sont locaux.
  Aucune image n'est envoyée sur le réseau.
- **Toujours en français** — interface, phrases, voix. Les contenus anglais sont
  traduits automatiquement si vous activez l'option.
- **Pensé pour 8 Go** — le modèle n'est sollicité que pour les pixels ; le reste
  est déterministe.

## Prérequis

- macOS 27 (les pièces jointes d'image du modèle système arrivent avec macOS 27)
- Apple Intelligence activé (Réglages Système → Apple Intelligence et Siri)
- Xcode 27 / Swift 6.4

## Compiler

```sh
cd VocalAI
./build-app.sh          # release → dist/VocalAI.app
./build-dmg.sh          # release + image disque → dist/VocalAI-<version>.dmg
./run.sh                # debug, puis lance l'app
```

`build-dmg.sh` produit une image disque signée avec la même identité que l'app,
avec la mise en page classique : glisser VocalAI dans Applications.

### Signature stable (recommandé)

macOS attache les autorisations à la signature du code. Une signature ad-hoc
change à chaque compilation et fait redemander les autorisations. Crée une fois
pour toutes une identité auto-signée :

1. Trousseau d'accès → Assistant de certification → Créer un certificat…
2. Nom : `VocalAI Dev`, Type : *Signature de code*.
3. Puis :

```sh
export VOCALAI_SIGN_ID="VocalAI Dev"
./build-app.sh
```

## Autorisations

Deux autorisations sont nécessaires, et une troisième est optionnelle :

| Autorisation | Pourquoi |
|---|---|
| **Accessibilité** | nommer les boutons, lire les champs, connaître la fenêtre |
| **Enregistrement de l'écran** | voir les images, les zones sans texte, le contenu web |
| Microphone | uniquement pour une future saisie vocale |

Après avoir accordé une autorisation, il faut parfois relancer l'application.

## Utilisation

| Geste | Effet |
|---|---|
| **Maintenir ⌃⌥ et pointer** | décrit en continu l'élément sous le curseur |
| **Touches d'activation** (menu) | ⌃⌥ (défaut), ⌃⇧, ⌥⇧, ⌥ seul, ⌃ seul |
| **Espace** (en maintenant ⌃⌥) | plus de détails, ou la suite du texte |
| **Échap** | arrête la voix, reste à l'écoute |
| **⌃⌥D** | décrit la fenêtre entière sous le curseur |
| **⌃⌥S** | répète la dernière description |
| **fn** ou **⌥ droit** (une tape seule) | où suis-je ? application, élément focalisé, fenêtre, champ |
| **⌃⌥P** | pause / reprise de la voix |
| **⌃⌥N** | suite du texte (paragraphe suivant) |
| Relâcher ⌃⌥ | arrête immédiatement |

Les touches d'activation se changent dans le menu **Touches d'activation ▸**.
Les combinaisons à une seule touche (⌥ seul, ⌃ seul) sont déconseillées : elles
se déclenchent aussi quand vous tapez avec cette touche. Les raccourcis
ponctuels ⌃⌥D, ⌃⌥S, ⌃⌥P et ⌃⌥N restent, eux, toujours sur ⌃⌥. La touche
d'annonce se choisit dans le menu **Touche d'annonce ▸** : **⌥ droit** (défaut)
ou **fn** (🌐). Elle est lue par une capture d'événements (`flagsChanged`), pas
par un raccourci Carbon. Une tape accompagnée d'une autre touche — fn+←, ou
⌥+e pour taper « é » — est ignorée.

## Aides à l'écoute

- **Annonce des changements** — une fenêtre, une feuille ou une boîte de dialogue
  qui apparaît est annoncée avec son titre et son contenu (menu, désactivable).
- **Sons d'état** — deux notes courtes distinguent « j'écoute » de « j'arrête »,
  sans dépendre de l'anneau visuel (menu, désactivable).
- **Formulaires** — un champ est décrit avec son nom, s'il est obligatoire, son
  contenu ou son exemple, et s'il est en erreur.
- **Vitesse de lecture** — 0,9× / 1,0× / 1,1×, commune à la voix Apple et à Kokoro.

L'anneau autour de l'élément indique l'état : bleu = écoute, orange = analyse,
vert = parole. Le menu de la barre des menus permet de changer la voix, le mode
détaillé, l'anneau et de vérifier les autorisations.

## Comment elle décide quoi dire

1. **Texte** (champ, paragraphe, page web) → lu tel quel, sans modèle.
2. **Contrôle** (bouton, case, lien, onglet, menu) → nom, rôle et état en
   français ; l'effet n'est annoncé que s'il est écrit dans l'aide ou la
   description de l'élément. Aucune invention.
3. **Image, graphique, zone inconnue** → capture de la zone, OCR d'abord, puis
   modèle local qui répond en français, diffusé phrase par phrase.
4. **Fenêtre** → application, titre, et principales zones interactives.

Le chemin rapide ne sollicite jamais le modèle : sur un Mac de 8 Go, c'est ce
qui permet de traverser une barre d'outils sans ralentir.

## Aperçu

Glyphe de la barre des menus, en clair et en sombre, avec l'état « à l'écoute » :

![Glyphe de la barre des menus](Packaging/icons/menubar-preview.png)

L'icône de l'application :

<p><img src="Packaging/icons/01-viseur-512.png" width="160" alt="Icône VocalAI"></p>

## Traduction

L'entrée **Traduire l'anglais en français** du menu (activée par défaut) fait
passer les phrases détectées comme anglaises par le moteur de traduction de
macOS, puis par le modèle local si la paire en→fr n'est pas installée. Seules
les phrases complètes sont traduites : un bouton nommé « Save » garde son
libellé d'origine, pour rester repérable à l'écran.

## Voix

Deux moteurs, interchangeables dans **Voix** :

| Moteur | Latence | Nature |
|---|---|---|
| **Apple** | ~0 ms | voix système, qualité « standard » par défaut |
| **Kokoro** (ff_siwis) | 300–470 ms par phrase | neurale locale, MLX, 82 M de paramètres |

Pour activer Kokoro : menu **Voix → Installer la voix Kokoro…** (~400 Mo, quelques
minutes) puis **Voix → Kokoro**. Quand Kokoro n'est pas installée, l'entrée
**Installer la voix Kokoro…** apparaît aussi directement dans le menu principal.
Une fois installée, **Voix → Réinstaller la voix Kokoro…** répare l'environnement
et **Voix → Désinstaller la voix Kokoro…** libère les ~670 Mo. Le débit se règle dans **Voix → Débit Kokoro**
(0,9× / 1,0× / 1,1×).

L'installation crée un environnement Python privé dans
`~/Library/Application Support/VocalAI/kokoro` (≈ 670 Mo) et télécharge le modèle
dans le cache Hugging Face (≈ 350 Mo). Le moteur tourne dans un processus séparé,
chargé une seule fois. Si Kokoro échoue, la voix Apple prend le relais sans
interruption.

Pour désinstaller : `rm -rf "~/Library/Application Support/VocalAI/kokoro"`.

## Diagnostic

```sh
./dist/VocalAI.app/Contents/MacOS/VocalAI --diagnostic
./dist/VocalAI.app/Contents/MacOS/VocalAI --describe-once
./dist/VocalAI.app/Contents/MacOS/VocalAI --kokoro-install
./dist/VocalAI.app/Contents/MacOS/VocalAI --kokoro-test
```

Le premier affiche les autorisations, la voix française retenue, la
disponibilité du modèle, une capture et une description de test. Le second
décrit l'élément actuellement sous le curseur.

## Limites connues

- Le premier appel au modèle prend plusieurs secondes (chargement), les suivants
  tournent autour de 2 à 5 s sur un M2 de 8 Go. Les phrases déjà produites sont
  prononcées pendant que la suite se génère.
- Les contenus protégés (DRM) sont noirs : l'app le dit au lieu d'inventer.
- Les applications sans arbre d'accessibilité (certains jeux, Electron non
  accessible) passent par l'OCR et le modèle, donc plus lentement.
- Une voix française « améliorée » ou « premium » se télécharge dans Réglages
  Système → Accessibilité → Contenu énoncé. Sans elle, la voix standard est
  utilisée.

## Structure

```
Sources/VocalAICore/   logique pure et testable (géométrie, vocabulaire, phrases)
Sources/VocalAI/       AppKit : écoute des touches, accessibilité, capture, voix
Tests/VocalAICoreTests 45 tests (géométrie, français, segmentation, doublons)
```

## Licence

MIT — voir [LICENSE](LICENSE).

Le code de VocalAI est libre. Trois choses restent régies par leurs propres
termes : le modèle **Kokoro** (Apache 2.0), **Apple Intelligence** et les voix
système (macOS), ainsi que les voix **Piper** utilisées dans les échantillons de
comparaison (voir leurs licences respectives).
