# Démo Kong + mesh7 : la porte et le geste

Un agent commercial (`sales-assistant`) agit pour un humain sur un CRM exposé en MCP. Kong est la porte : il vérifie le jeton et la portée de l'outil appelé. mesh7 est derrière : il juge l'appel, met les écritures en approbation humaine et trace qui a agi pour qui.

**Le message à faire passer : Kong ouvre la porte, mesh7 juge le geste, et la trace nomme l'humain derrière l'agent.**

Tout tourne en local avec des éditions libres : Keycloak 26.4, Kong OSS 3.9.3 (sans les plugins MCP Enterprise), mesh7.

## La scène

Cinq appels du même agent, dans `kong/scene.py` :

| # | Appel | Kong | mesh7 |
|---|---|---|---|
| 1 | alice lit une fiche client | passe | **allow** |
| 2 | alice modifie une fiche : Keycloak ne lui délègue pas `crm:write` | **403**, portée manquante | – |
| 3 | bob modifie une fiche (il a `crm:write`) | passe | **approbation humaine** |
| 4 | appel sans jeton | **401** | – |
| 5 | alice ment dans l'en-tête `Mcp-Name` : elle annonce une lecture et appelle une écriture | passe (il se fie à l'en-tête) | **400**, `-32020` : l'en-tête et le corps ne concordent pas |

Dans les traces de mesh7 (`mesh7/traces.jsonl`), chaque appel jugé porte `agent_id: sales-assistant` et `user_id: alice` ou `bob`. Aucun journal de Kong ne relie l'agent et l'humain de cette façon.

## Jouer

Il faut Docker, Python 3 et le binaire `mesh7` (https://github.com/KTCrisis/flux7-mesh, vérifié avec la 0.24.0). Ports utilisés en local : 8180 et 9188 (Keycloak), 9195 (mesh7), 8000 et 8001 (Kong).

```bash
cd kong-mesh7
(cd keycloak && docker compose up -d && ./setup.sh)     # royaume, organisations, membres, portées
kong/sync-key.sh                                         # clé publique du royaume dans kong.yml
(cd mesh7 && mesh7 serve --config config.yaml &)         # à lancer depuis mesh7/
(cd kong && docker compose up -d)                        # Kong sur :8000
python3 kong/scene.py
```

Pour tout arrêter : `(cd kong && docker compose down)`, arrêter mesh7, puis `(cd keycloak && docker compose down -v)`.

`sync-key.sh` est nécessaire à chaque nouveau volume Keycloak : le royaume importé reçoit une nouvelle clé, et le plugin `jwt` libre de Kong ne lit pas de JWKS.

## Ce qui est dans le dossier

- `keycloak/` : royaume `mesh7-demo`. Organisations offroad (alice commerciale, bob DSI) et velens (carol), client agent `sales-assistant`, portées `crm:read` et `crm:write`. `crm:write` n'entre dans un jeton que si l'utilisateur a le rôle `crm-writer` : Keycloak émet l'intersection de ce que l'agent peut demander, de ce que l'humain peut déléguer et de ce qui est demandé. `./token.sh alice crm:read crm:write` montre qu'alice n'obtient que `crm:read`.
- `mesh7/` : configuration (jetons Keycloak via JWKS, agent = `azp`, humain = `preferred_username`), politique `sales-assistant` (lectures autorisées, écriture en approbation, le reste refusé), et un faux CRM MCP en Python standard, copié de flux7-mesh.
- `kong/` : Kong DB-less. Le plugin `jwt` valide le jeton. Une `post-function` Lua lit l'en-tête `Mcp-Name` (spec MCP 2026-07-28) et exige la portée de l'outil.

**Identifiants de démo, locaux uniquement** : admin Keycloak `admin/admin`, mots de passe `<prénom>-demo`, secret client `sales-assistant-demo-secret`. Le flux par mot de passe ne sert qu'à la démo.

## Limites, à dire en démo

- **Les règles mesh7 de cette scène ne portent que sur le nom de l'outil.** Une liste de contrôle fine côté Kong ferait la même chose pour les appels 1 à 3. Ce que mesh7 ajoute ici : l'approbation humaine, la trace agent + humain, et le contrôle de concordance entre en-tête et corps (appel 5). Une décision sur la valeur d'un paramètre (URL, montant) n'est pas montrée.
- **Le mensonge d'en-tête n'est un argument que face à Kong OSS.** Avec les plugins MCP Enterprise, Kong lit le corps et refuse lui-même.
- **`tools/list` n'est pas filtré par portée** en édition libre : l'agent voit l'outil, Kong refuse l'appel. Le filtrage demande les plugins MCP Enterprise.
- mesh7 enregistre l'humain mais **sa politique ne décide pas encore sur lui ni sur son organisation**. Alice et bob sont différenciés par Keycloak (rôle) et par Kong (portée).
- Il faut un client qui envoie `Mcp-Method` / `Mcp-Name` (spec 2026-07-28). `scene.py` le fait, les clients actuels pas forcément.
- `KONG_UNTRUSTED_LUA=on` pour la démo. L'édition libre de Kong est gelée en 3.9.
