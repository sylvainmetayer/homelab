# Passerelle IA (ia.sylvain.cloud)

Procédure, pas un incident. La passerelle IA de Pangolin relaie les appels des
applis vers Anthropic (et OpenRouter, Infomaniak, le PC de Sylvain), une clé virtuelle par appli, chacune avec deux budgets (voir « Budgets »). Tout est en
Tofu : `tofu/pangolin_config/ai_gateway.tf` (détail dans le README du module).

## Tester une clé

Depuis un worktree à jour de `main`, `tofu/pangolin_config` initialisé :

```bash
K=$(mise exec -- tofu -chdir=tofu/pangolin_config output -json ai_gateway_keys | jq -r .essai)

# Format Anthropic
curl https://ia.sylvain.cloud/v1/messages -H "x-api-key: $K" \
  -H 'anthropic-version: 2023-06-01' -H 'content-type: application/json' \
  -d '{"model":"claude-haiku-5-5","max_tokens":50,"messages":[{"role":"user","content":"Bonjour"}]}'

# Format OpenAI (applis qui ne parlent qu'OpenAI)
curl https://ia.sylvain.cloud/v1/chat/completions -H "Authorization: Bearer $K" \
  -H 'content-type: application/json' \
  -d '{"model":"claude-haiku-5-5","max_tokens":50,"messages":[{"role":"user","content":"Bonjour"}]}'
```

- Remplacer `essai` par le nom de la clé de l'appli (`immich_power_tools`…).
- Ne jamais afficher la clé : pas d'`echo $K`, pas de `tofu output` brut dans
  un terminal partagé ou une session d'agent.
- `x-api-key` et `Authorization: Bearer` marchent tous les deux.
- La clé est `pangolin-key-<id>.<secret>` : l'output la donne déjà entière.

| Réponse | Sens |
|---|---|
| 200 | La clé, le modèle et le fournisseur marchent |
| 401 `Invalid API key` | Clé incomplète (secret seul, sans `pangolin-key-<id>.`), ou clé remplacée |
| 429 | Budget en tokens de la clé ou de l'organisation atteint (`essai` l'est exprès), ou limite de débit ou de dépense côté Anthropic |
| 4xx sur le modèle | Modèle absent de `local.ai_models` (liste d'autorisation) |

Pour Claude Code : `ANTHROPIC_BASE_URL=https://ia.sylvain.cloud`,
`ANTHROPIC_API_KEY=$K`.

## Modèles d'OpenRouter

Second fournisseur, pour les essais (clé `openrouter`). Format OpenAI
seulement, avec le nom OpenRouter du modèle (liste sur openrouter.ai/models) :

```bash
K=$(mise exec -- tofu -chdir=tofu/pangolin_config output -json ai_gateway_keys | jq -r .openrouter)
curl https://ia.sylvain.cloud/v1/chat/completions -H "Authorization: Bearer $K" \
  -H 'content-type: application/json' \
  -d '{"model":"mistralai/mistral-small-2603","max_tokens":50,"messages":[{"role":"user","content":"Bonjour"}]}'
```

- Pangolin route par nom de modèle : `claude-*` va chez Anthropic, ce qui
  correspond à `local.ai_openrouter_models` (`mistralai/*`, `openai/*`,
  `google/*`, `*:free`) chez OpenRouter. Un autre éditeur : un joker de plus.
- Toute clé virtuelle peut appeler ces modèles. Les `:free` gardent souvent
  les prompts (réglages de confidentialité du compte OpenRouter) : jamais de
  données de santé, de documents ni le chat du foyer.
- Le coût en dollars de Pangolin n'est qu'une estimation pour ces modèles ;
  la limite de crédit du compte OpenRouter est le vrai plafond.
- Couper : `local.ai_openrouter_enabled = false`, plan, apply. Aucune appli
  n'en dépend.
- Un `:free` qui répond 429 « temporarily rate-limited upstream » : saturé chez
  OpenRouter (constaté sur les Gemma 4), pas la passerelle ;
  réessayer plus tard ou prendre un modèle payant.

## Modèles d'Infomaniak

Troisième fournisseur : Infomaniak AI Tools, modèles ouverts
hébergés en Suisse, prompts non gardés. Format OpenAI seulement, avec le nom
Infomaniak du modèle :

```bash
K=$(mise exec -- tofu -chdir=tofu/pangolin_config output -json ai_gateway_keys | jq -r .openrouter)
curl https://ia.sylvain.cloud/v1/chat/completions -H "Authorization: Bearer $K" \
  -H 'content-type: application/json' \
  -d '{"model":"<modèle>","max_tokens":50,"messages":[{"role":"user","content":"Bonjour"}]}'
```

  La clé `openrouter` est bien la bonne ici : c'est la clé d'essai, et le
  fournisseur est choisi par le nom du modèle (`tofu/pangolin_config/ai_gateway.tf`
  n'a aucune clé `infomaniak`). Les budgets de
  cette clé (2 M tokens bloquants, 5 $ indicatifs) s'ajoutent donc à celui du
  fournisseur Infomaniak (1,4 M tokens, bloquant) : c'est lui qui arrête en premier.

- Modèles (liste relevée, la casse compte) :

  | Nom à envoyer | Modèle |
  |---|---|
  | `mistralai/Mistral-Small-4-119B-2603` (alias `mistral3`, `mistral24b`) | Mistral Small 4 |
  | `mistralai/Ministral-3-14B-Instruct-2512` | Ministral 3 14B |
  | `google/gemma-4-31B-it` | Gemma 4 31B |
  | `Qwen/Qwen3.5-397B-A17B-FP8` | Qwen 3.5 397B |
  | `Qwen/Qwen3.5-122B-A10B-FP8` | Qwen 3.5 122B |
  | `Qwen/Qwen3.8-27B-FP8` (alias `qwen3`) | Qwen 3.8 27B |
  | `moonshotai/Kimi-K2.6` | Kimi K2.6 |
  | `swiss-ai/Apertus-v1.5-70B`, `swiss-ai/Apertus-70B-Instruct-2509` | Apertus (EPFL, ETH) |

  La liste à jour : un appel avec un nom inconnu (ex. `"model":"x"`) ;
  Infomaniak répond 400 « The selected model is invalid » et donne tous les
  noms acceptés dans `context.values`. Le `/v1/models` de la passerelle ne les
  montre pas (catalogue de Pangolin).
- Routage : `claude-*` reste chez Anthropic (`claude*` bloqué chez
  Infomaniak : 403), `openai/*` et `*:free` chez OpenRouter, tout le reste chez
  Infomaniak (joker `*`), y compris une faute de frappe (400 d'Infomaniak).
  Les trois noms en `mistralai/` et `google/` ci-dessus tomberaient sous les
  jokers d'OpenRouter : ils sont déclarés en clés exactes chez Infomaniak
  (`local.ai_infomaniak_exact_models`), qui gagnent. Un nouveau modèle
  Infomaniak en `mistralai/`, `google/` ou `openai/` : l'y ajouter.
- Dans une appli : URL de base `https://ia.sylvain.cloud/v1`, la clé de
  l'appli, le nom du tableau. Open WebUI les propose déjà
  (`openwebui_ai_models`, rôle `openwebui`).
- Plafond : 5 € par mois (30 jours glissants) sur le fournisseur entier,
  toutes clés confondues, bloquant (429 au-delà) : 1,4 M tokens et 5,8 $.
  Pangolin ne connaît pas les prix d'Infomaniak : c'est le plafond en tokens
  qui bloque vraiment. Les montants : `local.ai_infomaniak_budget_*`.
- Couper : `var.ai_infomaniak_enabled = false`, plan, apply.
- Clés SOPS : `pangolin_ai_infomaniak_api_key` (jeton de l'API, manager
  Infomaniak, portée AI Tools) et `pangolin_ai_infomaniak_product_id` (GET
  `https://api.infomaniak.com/1/ai` avec ce jeton, champ `product_id`).

## IA maison (le PC de Sylvain)

Essai du 29/12/2026 : le modèle `maison` est servi par Ollama sur le PC, joint par
le Newt de ce PC (site `pc-sylvain`). Format OpenAI, chat seulement.

- Le modèle existe sous ce nom dans Ollama (`ollama cp gemma3:4b-it-qat maison`) :
  changer de modèle ne touche ni Pangolin ni les applis.
- L'API OpenAI ne règle pas la taille du contexte : au-delà du défaut d'Ollama,
  le début d'une longue conversation est coupé sans message. Pour plus, un
  `Modelfile` avec `PARAMETER num_ctx` au lieu de `ollama cp`.
- Ollama est arrêté par défaut. Arrêté, ou PC éteint : une erreur, sans bascule ;
  `maison*` est bloqué chez Infomaniak, dont le joker `*` prendrait la question.
  Aucune sonde, c'est l'état normal.
- Écrire `maison` en minuscules : la casse compte, `Maison` échappe au blocage
  et la question part chez Infomaniak.
- **Rien de sensible** : le journal garde les questions comme pour les autres
  modèles. Un papier privé se traite sur le PC, avec `anonymise`.
- Toute clé virtuelle peut demander ce modèle ; seul Open WebUI y sera réglé.
  Ses tokens comptent dans les budgets de la clé et de l'organisation : il
  consomme la part de Claude, et une clé épuisée bloque aussi `maison`.
- Une machine dédiée un jour : changer `site_id` et l'adresse de
  `pangolin_target.ai_maison`, rien d'autre.
- Tout retirer : le fournisseur, sa cible et son modèle ; garder le blocage chez
  Infomaniak tant qu'une appli connaît le nom.

## Traduction des formats

Depuis Pangolin 1.29, la passerelle traduit entre les formats d'OpenAI,
d'Anthropic et de Gemini, dans les deux sens, réponses au fil de l'eau comprises.
Une appli au format OpenAI atteint Claude, une appli au format Anthropic atteint
Mistral, Infomaniak ou `maison`. Ni les embeddings ni l'audio ne sont traduits, et
`temperature` reste transmise : les Claude à partir de 4.7 la refusent toujours.

- Le réglage est `allow_ai_translation` (`ai_gateway.tf`), « Allow API
  Translation » dans l'onglet « AI Gateway » de la ressource « Passerelle IA ».
- Symptôme s'il est éteint : 403 « No AI provider on this resource supports
  openai_chat » ou un modèle Claude refusé, dans toutes les applis sauf Popote.
- Retour en arrière : remettre `"openai_chat"` dans les `capabilities` du
  fournisseur `anthropic` (`ai_gateway.tf`), plan, apply.

## Masquage

`pangolin_ai_guardrail.org` (`ai_gateway.tf`) remplace, dans le texte des questions
de toutes les clés, les clés et jetons secrets, les cartes bancaires, les e-mails,
les IBAN, les numéros de sécurité sociale et les téléphones français par
`[IBAN]`, `[EMAIL]`… Le fournisseur et le journal des appels ne voient que la
version masquée. L'IA ne peut donc pas réécrire l'adresse qu'on lui donne.

- Pas vu : les noms, les adresses postales, les IBAN britanniques, italiens et
  néerlandais, un numéro écrit avec des tirets ou des barres, les images, les PDF
  joints, la consigne système, les réponses de l'IA.
- Un réglage prend effet en une dizaine de secondes.
- Une valeur à laisser passer : `allowed_values` de la règle. Une appli gênée :
  un `pangolin_ai_guardrail` à elle ne l'assouplit pas, la règle la plus stricte
  l'emporte ; retirer la règle du réglage commun et la poser sur les autres clés.
- Tout couper : `enabled = false`, plan, apply.

## Brancher une appli

1. Une entrée dans `local.ai_keys` (`ai_gateway.tf`) : description.
   PR, plan, apply : une clé créée.
2. Format de l'appli :
   - Anthropic : URL de base `https://ia.sylvain.cloud`.
   - OpenAI : `https://ia.sylvain.cloud/v1`, sortie JSON structurée
     (`response_format`) et documents joints compris.
   - Chaque format atteint tous les modèles, voir « Traduction des formats ».
3. Le rôle lit la clé dans le state :
   `(terraform_outputs.ai_gateway_keys.value | default({})).<clé> | default('')`,
   dans ses `defaults` (Karakeep, Papra, comme leurs secrets OIDC) ou dans un
   `set_fact` en `no_log: true` du playbook (`immich_power_tools`, `pi.yml`).
   Le fichier qui la porte est rendu en `0600` avec `diff: false`, et la config
   IA n'est rendue que si la clé est non vide. Réglée dans l'interface de
   l'appli (Nextcloud, HealthLog) : README du rôle.
4. Merge (déploiement CI, sauf `nas.yml`, `pve.yml`, `lxc.yml`, `demo-planning.yml` : à la main),
   puis un essai dans l'appli elle-même.

La conso par clé se lit dans l'interface de Pangolin (AI Gateway) ou par l'API (voir « Budgets »).

## Remplacer une clé (fuite)

Lire le plan affiché avant de répondre `yes` : une clé remplacée, rien
d'autre. Pas de fichier `-out` : un plan enregistré contient les secrets en
clair.

```bash
mise exec -- tofu -chdir=tofu/pangolin_config apply -replace='pangolin_virtual_api_key.ai["<clé>"]'
```

- Redéployer ensuite l'hôte de l'appli, qui garde sinon l'ancienne clé (401).
- La clé Anthropic elle-même (`pangolin_ai_anthropic_api_key`) :
  [rotation-des-secrets.md](rotation-des-secrets.md#cle-api-anthropic-passerelle-ia).
- La clé OpenRouter (`pangolin_ai_openrouter_api_key`) :
  [rotation-des-secrets.md](rotation-des-secrets.md#cle-api-openrouter-passerelle-ia).
- Le jeton Infomaniak (`pangolin_ai_infomaniak_api_key`) :
  [rotation-des-secrets.md](rotation-des-secrets.md#jeton-api-infomaniak-passerelle-ia).

## Budgets

Deux budgets par clé et deux pour l'organisation (`pangolin_ai_budget`,
`ai_gateway.tf`, avec Pangolin 1.27.0, qui corrige
fosrl/pangolin#4077), tous `monthly`, soit une fenêtre **glissante de 30 jours**
et non le mois civil :

- en **tokens**, `hard` : au-delà, 429 ;
- en **dollars**, `soft` : suivi seul, par choix (1.27 compte pourtant le coût
  des `claude-*-5-5`).

Les montants sont dans `local.ai_keys` (`budget_tokens`, `budget_usd`) et
`local.ai_budget_total_*`. La clé `essai` est bloquée dès l'apply, exprès :
elle sert à vérifier le refus. `karakeep` est à 5 M tokens (40 M jusqu'au
11/12/2026, le temps que son rattrapage du 9-10/11, ~30 M, sorte de la fenêtre). Un budget qui bloque à tort :
relever le montant par PR. Le plafond de dépense du workspace Anthropic reste le
dernier filet.

Un budget atteint envoie « Budget IA atteint » sur ntfy (`alerts.tf`) : au moment où
il est atteint, pas avant, et une fois par budget en 30 jours. Un budget commun ou
d'un fournisseur affiche `{{apiKeyName}}` tel quel, Pangolin n'envoyant pas de nom.

Lire la consommation (clé d'API Pangolin, lecture) :

```bash
# <api> : hôte de l'API d'intégration (pangolin_api_url, derrière int-api-allowlist),
# pas celui du tableau de bord. Période : les 30 derniers jours, comme la fenêtre.
curl -s -H "Authorization: Bearer $PANGOLIN_API_KEY" \
  "https://<api>/v1/org/<org>/logs/ai/usage/virtual-api-keys?timeStart=$(date -u -d '30 days ago' +%FT%TZ)&timeEnd=$(date -u +%FT%TZ)"
```

## Journal des appels

Gardé 90 jours (« AI Gateway Session Log Retention », réglage de
l'organisation : `log_retention_days_ai_sessions` de
`tofu/pangolin_config/org.tf`). Il garde les prompts et
les réponses en entier, sauf ce que le masquage a remplacé, dans la base de Pangolin et ses
sauvegardes. Pour l'éteindre : `0`, par PR.

## Points ouverts

- **Pas de filtre France/Allemagne** : Pangolin refuse les règles sur une
  ressource `inference` (`local.unruled_resources`, `rules.tf`).
