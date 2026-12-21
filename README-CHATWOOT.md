# Fork do ruby_llm — branch `develop`

Esta branch parte de `ruby_llm 1.16.0` (tag upstream `1.16.0`, commit `2cf34b9`)
e carrega correções pontuais que precisamos e que o upstream só resolveu na
linha 2.0.

## Por que ela existe

O upstream começou a reescrita da 2.0 um dia depois de publicar a 1.16.0.
Todas as correções que precisamos vivem sobre a refatoração de *protocols*,
que ainda não tem release estável. Ficamos na 1.16 e trouxemos só o que é
necessário.

## Versões

O Chatwoot consome **sempre uma tag imutável**, nunca a branch.

| Tag | O que é |
|---|---|
| `1.16.0` | referência ao upstream puro que serve de base (commit `2cf34b9`) |
| `1.16.1` | primeiras correções do fork: Gemini inline images, temperatura GPT-5, `systemInstruction` |
| `1.16.2` | semântica zero-vs-desconhecido em pricing/usage, pricing temporal, registry Gemini atualizado |
| `1.16.3` | `embedding_dimensions` como campo próprio; `metadata.status` verificado ponta a ponta |
| `1.16.4` | temperatura e reasoning consultados no registry, sem regex por id de modelo |
| `1.16.5` | embeddings declaram sua finalidade: `taskType` e `title` no Gemini, com capabilities por modelo |
| `1.16.6` | arquivos em resultado de tool chegam ao modelo como arquivo, em todo provider; registry atualizado |
| `1.16.7` | cache explícito do Gemini (`cachedContents`): criação e requisição que o referencia |
| `1.16.8` | chamada de ferramenta de outro provider aceita pelo Gemini 3 (assinatura documentada) |
| `1.16.9` | Anthropic com os modelos Claude 5.x: raciocínio devolvido íntegro, temperatura, recusa, `disabled`, `/v1/models`; registry atualizado |
| `1.16.10` | ferramenta em modo estrito: `strict: true` na OpenAI e na Anthropic, modo `VALIDATED` no Gemini; preço por faixa de tamanho do prompt (`prompt_tiers`) |
| `1.16.11` | escrita no cache de 1 hora da Anthropic separada da de 5 minutos, em tokens, preço e custo; correções de ReDoS do upstream (CVE-2026-67987 e 67991) |
| `1.16.12` | a atualização do registro mantém os preços que só ele e o `models.json` embarcado têm (ex.: escrita no cache de 1 hora), em vez de apagá-los |
| `1.16.13` | stream retentado recomeça do zero, com aviso ao chamador (`Chunk#restart?`); `PartialJSON` lê o que uma resposta estruturada já disse durante o stream |
| `1.16.14` | resultado de ferramenta marcado como erro (`Tool::ErrorResult`, `Message#tool_error?`): `is_error` na Anthropic, `status: "error"` no Bedrock |
| `1.16.15` | parâmetros das ferramentas em JSON Schema no Gemini 2.5 em diante (`parametersJsonSchema`): o objeto livre deixa de chegar ao modelo sem campos |
| `1.16.16` | a detecção de modelos de transcrição da Mistral (`voxtral`) deixa de usar regex de tempo polinomial (CVE-2026-67989) |
| `1.16.17` | resposta do provedor que diz que o dinheiro da conta acabou (limite de gastos, créditos esgotados, cota sem saldo) vira `PaymentRequiredError`, e não `RateLimitError` |
| `1.16.18` | `Chat#count_tokens`: os tokens de entrada da requisição que o chat enviaria agora, contados pelo endpoint do próprio provedor (Anthropic, Gemini, OpenAI) |
| `1.16.19` | conexões com os provedores reaproveitadas entre pedidos (`keep_alive_idle_seconds`, ausente por padrão) |

`RubyLLM::VERSION` acompanha a tag: a partir da `1.16.3` a constante é a
mesma coisa que a tag, e não mais a versão da base upstream. Ela ficou presa
em `1.16.0` até a `1.16.2` por causa de uma restrição externa que não existe
mais.

Fluxo: trabalha-se em `develop`, valida-se, publica-se uma tag nova, e o
`Gemfile` do Chatwoot passa a apontar para ela.

### 1.16.1 — correções herdadas

| Commit | Origem | O que faz |
|---|---|---|
| `addf884` | cherry-pick `0f0ba2d1` | Gemini deixava cair imagens inline em respostas que misturam texto e imagem |
| `9b1fbfd` | cherry-pick `d7040333` | temperatura só é forçada a 1.0 nos modelos GPT-5 que de fato a recusam |
| `9b98e97` | patch manual | mensagens `:system` vão em `systemInstruction`, e não como turno `user` em `contents` |

O terceiro é uma reimplementação, não um cherry-pick: o commit upstream
correspondente (`3c9f429`) atravessa a refatoração de protocols e conflita
em ~20 arquivos.

### 1.16.2 — zero versus desconhecido, e pricing temporal

O tema é um só: **ausência de informação não pode virar `0`.** A lib passa a
distinguir três estados em todo caminho de pricing e usage:

- **conhecido** — um número com que dá para calcular;
- **efetivamente zero** — `0.0`, um preço que o provider realmente cobra;
- **desconhecido** — `nil`, a ausência de informação.

Consumidores como o Chatwoot dependem dessa distinção para decidir entre
persistir um custo, persistir zero, ou registrar que não há custo apurável.

**Pricing**

- `Gemini::Capabilities.pricing_for` não devolve mais o fallback inventado de
  `$0.075/$0.30` para famílias desconhecidas — devolve ausência de pricing.
- `OpenAI::Capabilities` tinha o mesmo defeito (`$0.50/$1.50` para a família
  `other`) e foi corrigido junto.
- `Model::PricingTier` deixou de descartar `0.0`. Um preço zero é um preço
  conhecido; só `nil` é descartado.
- `gemini-embedding-001` não é mais classificado como gratuito: só os
  embedders legados (`text-embedding-004`, `embedding-001`) de fato são.

**Usage**

- `Embedding#input_tokens` agora é `nil` quando o provider não reportou usage,
  e ganhou `#input_tokens?` e `#cost`.
- Gemini embeddings passam a ler o `usageMetadata.promptTokenCount` que a API
  realmente devolve (`BatchEmbedContentsResponse`) em vez de gravar `0`.
- Vertex AI embeddings passam a somar `embeddings.statistics.token_count`.
- OpenAI e Mistral embeddings não convertem mais usage ausente em `0`.
- `Gemini::Chat` e `Gemini::Transcription` deixam output tokens desconhecidos
  como `nil` quando a resposta não traz contagem, alinhando com o streaming,
  que já fazia certo.
- `OpenAI::Chat` não afirma mais `0` cache writes quando a resposta é omissa.

**Pricing temporal**

`Model::PricingSchedule` permite que um tier carregue uma lista datada de
preços. A API existente não muda — `model.pricing.text_tokens.input` devolve o
preço vigente agora — e ganha `pricing.at(time)` e `Cost.new(..., at:)` para
precificar uma chamada no momento em que ela aconteceu.

Existe porque Google anunciou preço promocional para 3.6/3.7 Flash com data de
virada conhecida. Gravar só o preço de hoje deixaria o registry errado a partir
de 01/01/2027; gravar só o de amanhã o deixa errado até lá.

**Registry**

Atualizado via o caminho oficial (`Models.refresh!` com `GEMINI_API_KEY`), não
por edição manual. Resultado: +13 modelos Gemini (incluindo `gemini-3.6-flash`
e `gemini-3.7-flash`), zero remoções, e 29 entradas corrigidas — a maioria
perdendo o pricing inventado ou ganhando `reasoning`/`caching`.

Três proteções foram adicionadas ao merge para que um refresh não desfaça o
trabalho nem apague informação boa:

1. um schedule vindo do provider vence um preço plano do models.dev — o
   models.dev não tem como expressar mudança de preço com data;
2. uma entrada models.dev **sem** `metadata.cost` nunca precificou nada, então
   o preço que estiver nela veio de um refresh anterior do próprio provider e
   não pode ser relido como se fosse fato do models.dev;
3. um modelo que o refresh não viu é **preservado**, não deletado. O
   `ListModels` do Gemini não retorna os modelos imagen e veo, e o que uma
   chave enxerga varia — ausência de uma listagem não prova aposentadoria, e
   apagar quebra chamadas que ainda funcionam. O pricing do modelo preservado
   é re-derivado do provider, para que um preço inventado antigo não sobreviva
   só por o modelo estar fora da listagem.

### 1.16.3 — dimensão de embedding como campo próprio, e `metadata.status`

**O problema**

O `models.dev` não tem campo para largura de vetor. Nas entradas de embedding
ele coloca um número em `limit.output` — que o RubyLLM mapeia para
`max_output_tokens`, o limite de *tokens gerados*. Às vezes esse número
coincide com a dimensão (`text-embedding-3-large`: 3072), às vezes não é nada
(`gemini-embedding-001`: **1**). Quem lê o limite de tokens como dimensão
acerta num modelo e cria um vetor de 1 dimensão no seguinte.

**A correção**

`embedding_dimensions` passa a ser campo de primeira classe do `Model::Info`,
com objeto de valor próprio (`RubyLLM::Model::EmbeddingDimensions`), entrada no
schema do registry, coluna opcional no registry ActiveRecord e presença no
`to_h`/JSON. `limit.output` continua significando exatamente o que sempre
significou — e nunca mais é lido como dimensão.

Formato:

```json
"embedding_dimensions": {
  "default": 3072,
  "configurable": true,
  "supported": [768, 1536, 3072],
  "min": 128,
  "max": 3072
}
```

- `default` — a largura devolvida quando nada é pedido;
- `configurable` — se o modelo aceita parâmetro de dimensão (Matryoshka);
- `supported` — a lista discreta que o provider documenta, quando existe;
- `min`/`max` — a faixa contínua, quando o provider documenta uma.

Modelo de largura fixa carrega só `{ "default": n, "configurable": false }`.
Nada é inferido além do que o provider afirma: um modelo configurável sem faixa
publicada (`codestral-embed`) fica sem `min`/`max` em vez de ganhar limites
inventados, e uma largura desconhecida continua `nil`, não `0`.

`gemini-embedding-001` fica representado como acima: padrão 3072, faixa
128–3072, e 768/1536/3072 como as dimensões recomendadas pelo Google — tudo
convivendo com `max_output_tokens: 1`, que continua sendo o que o `models.dev`
diz sobre tokens.

API no `Model::Info`:

| Método | Devolve |
|---|---|
| `embedding_dimensions` | o objeto de valor, ou `nil` |
| `default_embedding_dimensions` | `Integer` ou `nil` |
| `configurable_embedding_dimensions?` | `true`/`false` |
| `supports_embedding_dimensions?(n)` | se `n` é uma largura válida |

A largura vem das capabilities do provider (OpenAI, Gemini/Vertex, Mistral,
Bedrock), não do `models.dev`. `Gemini::Capabilities.max_tokens_for` deixou de
devolver `768` para os embedders: aquilo era a dimensão usando o nome errado.

**Normalização de modalidades**

Modelos de embedding que só existem na listagem do provider (Azure e Gemini não
reportam modalidades; Mistral diz que `mistral-embed` produz `text`) passavam
pelo merge sem a normalização que o caminho do `models.dev` já fazia, e saíam
do registry tipados como `chat` — fora de `RubyLLM.models.embedding_models`. A
mesma normalização passou a valer para eles: 14 entradas corrigidas.

**`metadata.status`**

Verificado ponta a ponta (`models.dev` → parsing → `Model::Info` → merge com
provider → `to_h` → JSON → refresh → ActiveRecord) e coberto por testes. O
campo já era preservado; nenhuma camada nova foi criada. O que se acrescentou
foram leitores tipados — `Model::Info#status` e `#deprecated?` — que aceitam a
chave como símbolo ou string, já que uma coluna `jsonb` devolve string.

Regras que continuam valendo, agora com teste que as fixa:

- disponibilidade **não** se decide por nome de modelo;
- não existe blacklist local (`gemini-2.5-*` inclusive);
- se o `models.dev` não marca um modelo como `deprecated`, o RubyLLM devolve
  `nil` — corrigir o dado é responsabilidade da fonte, não do fork.

**Consumo no Chatwoot**

Passa a ser possível ler `model.default_embedding_dimensions` em vez de usar
`limit.output`/`max_output_tokens` como fallback de dimensão, e
`model.status` / `model.deprecated?` para decidir se um modelo entra em novas
seleções. Nenhuma regra de seleção ou de UI vive aqui.

Registries ActiveRecord ganham a coluna `embedding_dimensions` (`jsonb`/`json`)
via `bin/rails generate ruby_llm:upgrade_to_v1_16_3`. Sem a migração o resto do
round-trip continua funcionando; só a largura não é persistida.

### 1.16.4 — temperatura e reasoning saem do registry, não do nome do modelo

**O problema**

Duas capabilities que o registry já descrevia estavam sendo re-derivadas fora
dele.

A temperatura era decidida por regex sobre `model.id`, em
`OpenAI::Temperature`: `/^o\d/`, `/^gpt-5(\.\d+)?(-\d{4})?$/` e
`/^gpt-5(\.\d+)?-pro/`. `gpt-5-mini` e `gpt-5-nano` não casam com nenhuma
delas e recebiam `temperature`, que a API recusa — o `models.dev` afirma
`temperature: false` para os dois. E os ids que casavam tinham a temperatura
**reescrita para 1.0**, um valor que quem chamou nunca pediu, trocado em
silêncio.

O reasoning tinha o dado (`capabilities` inclui `reasoning`;
`metadata.reasoning_options` quando a fonte enumera) e nenhuma API para
perguntar por ele. `reasoning_options` existe em 30 modelos — anthropic 17,
gemini 8, mistral 3, deepseek 2 — e em **nenhum** da OpenAI: ler a ausência da
enumeração como ausência de suporte silenciaria a linha inteira.

E `with_thinking(budget:)` na OpenAI era no-op silencioso: aceito pela API
pública da lib e descartado antes do payload.

**A correção**

`Model::Info` ganha as perguntas, e a normalização passa a consultá-las:

```ruby
model.supports_temperature?          # true | false | nil
model.rejects_temperature?           # só true quando o registry afirma false
model.supports_reasoning?            # capability, independente das options
model.reasoning_efforts              # ["low", "medium", "high"] ou []
model.supports_reasoning_effort?(:medium)
model.supports_reasoning_budget?(2048)
model.minimum_reasoning_budget
model.maximum_reasoning_budget
```

Três estados, não dois — mesma semântica de `metadata.status`. `true` e
`false` são afirmações da fonte; `nil` é a fonte não dizendo nada. Um modelo
sem `reasoning_options` não é um modelo sem reasoning: é um modelo cujas
opções a fonte nunca enumerou.

Modelo que recusa temperatura tem o parâmetro **omitido**, não substituído por
1.0 — o default do próprio modelo prevalece, que é o que a API faz de todo
jeito.

`with_thinking(budget:)` na OpenAI passa a levantar `ArgumentError`. Isso é
propriedade do *endpoint*, não do modelo: chat completions dirige o raciocínio
por `reasoning_effort` e não tem campo para budget, então nenhuma consulta ao
registry decide — vale igual para Azure, DeepSeek, xAI, Perplexity, Ollama,
GPUStack e Mistral, que falam o mesmo dialeto. Mesma convenção que o Anthropic
já usava para um budget que o modelo não aceita.

Sem lista local de modelos, sem allowlist, sem exceção por família.

**Payloads**

| Chamada | Antes | Depois |
|---|---|---|
| `gpt-5-mini` + `with_temperature(0.2)` | `temperature: 0.2` (400) | omitida |
| `gpt-5` + `with_temperature(0.2)` | `temperature: 1.0` | omitida |
| `gpt-4o` + `with_temperature(0.2)` | `0.2` | `0.2` |
| `gpt-5.4` + `with_thinking(effort:)` | `reasoning_effort` | `reasoning_effort` |
| `gpt-5.4` + `with_thinking(budget:)` | descartado | `ArgumentError` |
| Gemini | `thinkingLevel` / `thinkingBudget` | inalterado |

**Ressalva**

Ids que chegam ao registry só pela listagem do provider — snapshots datados
(`o1-2024-12-17`, `gpt-5-2025-08-07`) e previews (`gpt-4o-search-preview`,
`gpt-5-search-api`) — não têm `metadata.temperature`. Como `nil` não é `false`,
esses passam a receber a temperatura configurada, onde a regex acertava dois
deles por acidente. É um erro visível da API em vez de um valor trocado em
silêncio, e o alcance é pequeno: `Chat#temperature` é `nil` por padrão, então
só atinge quem chama `with_temperature` explicitamente nesses ids. Corrigir o
dado é da fonte, não do fork.

**Consumo no Chatwoot**

Dá para perguntar ao modelo, antes de montar a chamada, se ele aceita
temperatura e como o raciocínio dele é dirigido, em vez de manter uma tabela
de ids do lado de cá. `nil` deve ser tratado como desconhecido, não como não.

Sem migração: nada de novo é persistido, tudo sai de `metadata`, que o
registry já carrega.

### 1.16.6 — arquivos em resultado de tool

**O problema**

Uma tool pode responder com um `RubyLLM::Content` com anexos -- a imagem que
ela buscou, o PDF que ela leu --, e o `Chat` guarda esse `Content` na mensagem
de tool. O que cada provider fazia com ele:

| Provider | Antes |
|---|---|
| Anthropic | blocos `image`/`document` dentro do `tool_result` -- correto |
| OpenAI (e os compatíveis) | partes `image_url`/`file` numa mensagem `role: tool`, que a Chat Completions só aceita com texto: requisição recusada |
| Gemini / Vertex AI | as partes dentro de `functionResponse.response.content`: o modelo recebia o base64 como string de dado, e não como imagem |
| Bedrock | `attachment.for_llm` num bloco de texto: o data URI inteiro como texto |

**A correção**

O contrato da tool não muda: ela devolve `Content` com anexos. Cada provider
entrega os arquivos pelo canal que a API tem para arquivos.

- **Anthropic** -- como já era.
- **Bedrock** -- os anexos viram os blocos `image`/`document` do Converse, que
  o `toolResult` aceita, pelo mesmo `Media.render_content` das mensagens.
- **Gemini 3** -- imagens (`png`, `jpeg`, `webp`), PDF e `text/plain` vão
  DENTRO do `functionResponse`, em `parts` com `inline_data` e `display_name`,
  e o `response` aponta para cada um por `{"$ref": display_name}`. É o recurso
  "multimodal function responses", documentado para a série Gemini 3.
- **Gemini anterior ao 3, ou tipo que o `functionResponse` não aceita** (um
  áudio) -- o arquivo vai AO LADO, como parte do mesmo turno, depois de todas
  as function responses daquele turno.
- **OpenAI e todo provider sem suporte** -- `RubyLLM::ToolResultAttachments`:
  cada resultado de tool fica com o texto dele e diz que os arquivos vêm a
  seguir, e os arquivos de toda a sequência de resultados vão numa mensagem
  `user` logo depois do último -- a API exige cada resultado colado na chamada
  que o pediu. O provider declara o que a API dele faz em
  `Provider#tool_results_carry_attachments?`; o padrão é não carregar, que é
  o caminho seguro para um provider novo.

O histórico do `Chat` não muda: a realocação acontece na lista que está sendo
renderizada, e a mensagem de tool continua guardando o `Content` que a tool
devolveu.

**Registry**

A tag também leva a atualização do `models.json`/`aliases.json` a partir do
models.dev (`cb15660`). Três specs que fixavam exemplos no dado do registry
foram atualizados para modelos que continuam no cenário que eles descrevem
(`lyria-3-pro-preview` ganhou preço, `gpt-5.4` passou a enumerar opções de
reasoning). A validação do `models.json` contra o schema voltou a rodar -- o
`json-schema` 6.2 lia o schema pelo caminho com `JSON.parse(..., quirks_mode:)`,
opção que o `json` 3.0 removeu, e agora recebe o schema já lido. Os dois
exemplos de `with_schema` com `anthropic/claude-haiku-4-5` passaram a rodar --
o registry agora declara saída estruturada no modelo -- e ganharam cassetes
gravadas contra a API.

### 1.16.5 — embeddings declaram sua finalidade

**O problema**

O `gemini-embedding-001` produz vetores **assimétricos**: o mesmo texto
embeddado como documento a ser indexado e como consulta que vai buscá-lo não
dá o mesmo vetor. Quem sabe de que lado está é a aplicação, e o
`EmbedContentRequest` tem os campos para ela dizer — `taskType` e, para
documentos, `title`. O RubyLLM mandava só `model`, `content` e
`outputDimensionality`; não havia como pedir nenhum dos dois.

A falta é silenciosa: todo RAG construído sobre a lib indexava e consultava
com vetores de propósito geral, sem erro e sem sintoma. Medido contra a API,
o que ficava de fora mexe no vetor e não é cosmético —
`cos(doc_sem_task, doc_com_RETRIEVAL_DOCUMENT) = 0.827` e
`cos(doc_task, doc_task+title) = 0.928`.

**A correção**

`RubyLLM.embed` aceita `task:` e `title:`:

```ruby
# indexação
RubyLLM.embed(texto, model: "gemini-embedding-001", dimensions: 1536,
              task: :retrieval_document, title: "Política de reembolso")

# busca
RubyLLM.embed(consulta, model: "gemini-embedding-001", dimensions: 1536,
              task: :retrieval_query)
```

`RubyLLM::Embedding::Task` é o vocabulário provider-agnostic — os oito tipos
que o EmbedContent documenta (`retrieval_document`, `retrieval_query`,
`semantic_similarity`, `classification`, `clustering`, `question_answering`,
`fact_verification`, `code_retrieval_query`) — e guarda a única regra que liga
tarefa e título: `title:` só acompanha `:retrieval_document`, como o Google
afirma ("Only applicable when TaskType is `RETRIEVAL_DOCUMENT`"). Aceita
`:retrieval_document`, `"retrieval_document"` ou `"RETRIEVAL_DOCUMENT"`.

Cada adapter traduz para o que sua API tem de fato: o Gemini manda
`taskType`/`title` em cada request do `batchEmbedContents`, o Vertex AI manda
`task_type`/`title` em cada instance do `:predict`, e a OpenAI — cujo
`/v1/embeddings` não tem o conceito, só `input`, `model`, `dimensions`,
`encoding_format` e `user` — manda exatamente o que sempre mandou.

**Capabilities por modelo**

Quais tarefas um modelo aceita é pergunta ao `Gemini::Capabilities`, ao lado
de `embedding_dimensions_for`; provider sem essa capability não aceita
nenhuma. Tarefa que o modelo escolhido não honra **levanta erro**, em vez de
ser descartada — é o que impede o uso silencioso.

Isso importa mais onde a API aceita e ignora: o `batchEmbedContents` recebe um
`taskType` para `gemini-embedding-2`, responde 200 e devolve vetor idêntico ao
que devolve sem ele (medido: cosseno 1.0). O cookbook do Google diz que nesse
modelo a instrução de tarefa vai no próprio texto. Recusar é a única forma de
quem chamou descobrir que o pedido não foi honrado. O legado `embedding-001`,
que antecede o parâmetro, também não aceita nenhuma.

**Payloads**

| Chamada | Antes | Depois |
|---|---|---|
| Gemini + `task: :retrieval_document, title:` | impossível | `taskType` + `title` no request |
| Gemini + `task: :retrieval_query` | impossível | `taskType`, sem `title` |
| Gemini sem `task:` | `model`/`content`/`outputDimensionality` | idêntico |
| OpenAI, com ou sem `dimensions:` | `model`/`input`/`dimensions` | idêntico |
| `gemini-embedding-2` + `task:` | — | `UnsupportedEmbeddingTaskError` |
| OpenAI + `task:` | — | `UnsupportedEmbeddingTaskError` |
| `title:` sem tarefa de documento | — | `InvalidEmbeddingTaskError` |

**Dimensionalidade e normalização**

`dimensions:` continua indo para o parâmetro que cada provider publica —
`dimensions` na OpenAI, `outputDimensionality` no Gemini,
`parameters.outputDimensionality` no Vertex. O que passa a estar documentado é
o que vem de volta: a OpenAI normaliza os vetores em qualquer largura,
inclusive depois de encurtar; o `gemini-embedding-001` normaliza **só** na
largura nativa. Medido: ‖v‖ = 1.0 em 3072, 0.70 em 1536, 0.58 em 768. O
`gemini-embedding-2` normaliza em toda largura.

A lib não normaliza nada por conta própria — reescalar o vetor de um provider
por baixo do pano seria trocar o significado da resposta em silêncio. Fica com
quem consome, e o guia de embeddings diz quem deve o quê.

**Consumo no Chatwoot**

Indexar com `task: :retrieval_document` (e `title:` quando o documento tiver
um), buscar com `task: :retrieval_query`, e manter os dois lados coerentes: um
índice de documento consultado com vetores de propósito geral degrada o
resultado sem acusar erro. Usando `gemini-embedding-001` em largura reduzida,
normalizar antes de gravar. Um `title:` vale para todos os textos da mesma
chamada — serve para trechos de um mesmo documento, não para documentos
diferentes.

Chamadas existentes seguem idênticas: sem `task:`, todo payload é byte a byte
o que era. Sem migração — nada de novo é persistido.

## Fontes do pricing de 3.6/3.7 Flash

Preços validados contra a página oficial de pricing do Google Cloud
(Vertex AI / Agent Platform), tier Standard, região Global:

| Janela | Input | Output | Cached input |
|---|---|---|---|
| até 2026-12-31 | $0.75 | $3.75 | $0.075 |
| a partir de 2027-01-01 | $1.50 | $7.50 | $0.15 |

Input cobre texto, imagem, vídeo e áudio na mesma linha — não há preço de áudio
separado para esses modelos. Cache *storage* explícito é cobrado por
token-hora, unidade que o registry não sabe representar, então cache write fica
desconhecido.

Ressalva: `ai.google.dev` e `docs.cloud.google.com` estavam bloqueados por
política de egress durante a coleta, então a validação usou a página do Google
Cloud. Os preços por token de Vertex e da Developer API historicamente
coincidem, mas isso não foi confirmado contra `ai.google.dev`.

## CI

Um workflow só, `.github/workflows/ci.yml`, e sob demanda ("Run workflow"):
gitleaks, RuboCop e a suíte em **Ruby 3.4 + Rails 7.1**, a combinação em que o
Chatwoot roda. Roda-se antes de publicar uma tag.

Os workflows do upstream saíram: disparavam em `main`, que este fork não usa,
testavam uma matriz de versões que ninguém consome aqui e tinham um job de
release que publicaria a gem -- e o Chatwoot consome o fork por git ref, nunca
pela gem.

## Fronteira

O RubyLLM responde fatos técnicos: o modelo existe, pertence a que provider,
que capabilities tem, que usage foi efetivamente reportado, que pricing
confiável se aplica. Nenhuma regra de produto do Chatwoot vive aqui.

## Como atualizar o registry

```sh
GEMINI_API_KEY=... OPENAI_API_KEY=... ANTHROPIC_API_KEY=... bundle exec rake models
```

Requer acesso a `models.dev` e às APIs dos providers. Sem elas o refresh é
inócuo: mantém o que já está em `models.json`.

## Quando abandonar este fork

Assim que `ruby_llm 2.0` tiver release ou RC estável publicado no RubyGems.

Migrar é apagar o fork e voltar para a gem publicada — checando antes se as
correções de 1.16.2, 1.16.3 e 1.16.4 chegaram ao upstream, porque várias delas
não são cherry-picks de commits existentes.

### 1.16.7 — cache explícito do Gemini

**O problema**

O cache implícito do Gemini é "melhor esforço". Medido no `gemini-3.8-flash`
com um prompt de sistema de ~5k tokens mais ferramentas: nada abaixo de ~6.144
tokens no total, e acima disso só acerta quando a requisição é praticamente
idêntica à anterior -- uma rodada nova de conversa, ou a volta de uma
ferramenta, quase nunca aproveitava o cache.

O cache explícito (`cachedContents`) é lido em toda requisição que o nomeia,
enquanto ele existir. A lib não tinha como criá-lo, e uma requisição com
`cachedContent` levava junto `systemInstruction` e `tools`, que o Gemini
recusa com 400 quando o cache já os contém.

**O que entra**

`Gemini::CachedContents`, incluído no provider:

- `cached_content_payload(messages, tools:, model:)` -- o que o cache guarda:
  o mesmo `systemInstruction` e as mesmas declarações de ferramenta que a
  requisição levaria, formatados pelo mesmo código. Quem usa pode derivar a
  chave do cache desse payload: prompt ou ferramenta diferente, cache
  diferente.
- `create_cached_content(payload, ttl:)` -- cria o cache por `ttl` segundos e
  devolve nome, expiração e tokens. O prazo é fixo: usar o cache não o renova.
- `Provider#finalize_payload` -- a última palavra sobre o payload, depois de
  os `params` do chamador entrarem nele. No Gemini, uma requisição com
  `cachedContent` perde `systemInstruction`, `tools` e `toolConfig`. As
  ferramentas continuam registradas no `Chat`, e as chamadas que o modelo
  fizer são executadas como sempre.

Uso: `chat.with_params(cachedContent: cache.name)`.

Validado contra a API: com cache de 4.973 tokens (prompt + uma ferramenta),
as duas idas ao modelo de uma rodada com chamada de ferramenta vieram com
`cachedContentTokenCount` 4.973. O mínimo do cache explícito no 3.8 Flash é
1.024 tokens (`Cached content is too small ... min_total_token_count=1024`).

### 1.16.8 — histórico de outro provider no Gemini 3

O Gemini 3 recusa, com 400 ("Function call is missing a thought_signature"),
uma conversa cujo histórico traz uma chamada de ferramenta sem assinatura. É o
caso de uma conversa que começou em outro provider -- a troca para um modelo
reserva no meio de uma rodada com ferramentas.

`Gemini::Tools#format_tool_call` passa a dar à primeira chamada do turno a
assinatura que o Gemini documenta para chamadas que ele não escreveu
(`skip_thought_signature_validator`), quando nenhuma delas tem assinatura e o
modelo é da série 3 em diante. A assinatura que o próprio Gemini escreveu
continua indo como veio, e os modelos anteriores não recebem nada.

Validado contra a API: histórico com chamada de ferramenta sem assinatura,
`gemini-3.8-flash`, resposta normal.

### 1.16.9 — Anthropic: modelos Claude 5.x de ponta a ponta

**O problema**

Os modelos atuais da Anthropic (Claude Opus 5.5, Sonnet 5.5, Haiku 5.5,
Fable 5.1) mudaram o contrato que o provider assumia, e cinco defeitos
apareciam assim que se usava um deles com ferramentas:

- **raciocínio devolvido errado.** Esses modelos pensam por padrão e devolvem
  o raciocínio *omitido*: blocos `thinking` com texto vazio e uma assinatura.
  Um turno de ferramentas pode trazer mais de um, entre o texto e as
  chamadas. A lib guardava só o primeiro, juntava os textos e, sem texto,
  devolvia a assinatura como `redacted_thinking` — e só quando o chamador
  tinha pedido `with_thinking`. A API recusa (400) um turno cujo raciocínio
  volta editado, fundido ou pela metade, e pede os blocos de volta em todo
  turno de ferramentas;
- **temperatura enviada a quem a recusa.** O registry afirma
  `temperature: false` para os modelos atuais, e a API responde 400 a
  qualquer temperatura; o provider da Anthropic não consultava o registry;
- **recusa lida como resposta.** `stop_reason: "refusal"` é um 200 sem
  resposta utilizável, e saía como uma mensagem vazia;
- **`effort: :none` não desligava nada.** Omitir `thinking` não desliga o
  raciocínio desses modelos: ele é o padrão. E no Opus 5.5 ele não pode ser
  desligado (`disabled` dá 400);
- **o registry ficava com a palavra do models.dev sobre raciocínio**, mesmo
  quando a própria API diz outra coisa: o models.dev não afirma que o
  raciocínio do Opus 4.7/4.8 e do Opus 5 pode ser desligado, e a API afirma.

**A correção**

- `Thinking#blocks` guarda o turno exatamente como a API o devolveu, quando
  ele traz raciocínio; o provider o devolve igual, em qualquer configuração de
  raciocínio da requisição. A API descarta sozinha o que o modelo de destino
  não lê. `text` e `signature` continuam sendo o resumo legível.
- `Providers::Temperature` (antes `OpenAI::Temperature`) vale também para a
  Anthropic: temperatura recusada pelo registry é omitida.
- `RubyLLM::RefusalError` (subclasse de `RubyLLM::Error`), com `category`
  vinda de `stop_details`, levantado na resposta síncrona e no `message_delta`
  do streaming.
- `with_thinking(effort: :none)` manda `thinking: {type: "disabled"}` quando o
  registry diz que o modelo aceita (`toggle`), e levanta `ArgumentError` quando
  não aceita — em vez de deixar o modelo pensar em silêncio.
- `Anthropic::Models` lê de `/v1/models` a janela de contexto, o teto de saída,
  as capacidades e, da árvore `capabilities`, as `reasoning_options`: os
  esforços aceitos, `toggle` quando `thinking.types.disabled` é aceito e
  `budget_tokens` quando `enabled` é. Na fusão com o models.dev, as opções de
  raciocínio que a listagem do provider afirma vencem; um modelo carregado do
  registry anterior não conta como listagem.

**Payloads**

| Chamada | Antes | Depois |
|---|---|---|
| turno de ferramentas com 2 blocos `thinking` omitidos, sem `with_thinking` | blocos descartados | turno devolvido igual |
| o mesmo, com `with_thinking(effort:)` | 1 `redacted_thinking` com a assinatura (400) | turno devolvido igual |
| `claude-opus-5-5` + `with_temperature(0.2)` | `temperature: 0.2` (400) | omitida |
| `claude-haiku-4-5` + `with_temperature(0.2)` | `0.2` | `0.2` |
| `stop_reason: "refusal"` | mensagem vazia | `RubyLLM::RefusalError` |
| `claude-haiku-5-5` + `effort: :none` | `thinking` omitido (pensa) | `thinking: {type: "disabled"}` |
| `claude-opus-5-5` + `effort: :none` | `thinking` omitido (pensa) | `ArgumentError` |

**Ressalvas**

- O streaming continua montando o raciocínio pelo acumulador genérico (texto
  e primeira assinatura), sem `Thinking#blocks`: um turno de ferramentas
  transmitido por streaming ainda não volta íntegro.
- O Haiku 5.5 tem preço por faixa de tamanho do prompt (acima de 100 mil
  tokens a entrada custa 5x). O models.dev publica as faixas (`cost.tiers`) e
  o registry guarda só a primeira: acima de 100 mil tokens o custo sai
  subestimado.
- A escrita de cache de 1 hora custa 2x a entrada, e o registry só tem o preço
  da de 5 minutos (`cache_write_input_per_million`).
- Os modelos 5.5 e o Fable 5.1 recusam `tool_choice` forçado (`any`/`tool`); o
  registry não descreve isso, e a lib manda o que o chamador pedir.

**Registry**

Atualizado pelo caminho oficial a partir do models.dev, sem chave de provider:
entram `claude-sonnet-5-5` e `claude-haiku-5-5`. As opções de raciocínio de
`/v1/models` só chegam ao `models.json` num `rake models` com
`ANTHROPIC_API_KEY`.

**Consumo no Chatwoot**

`RubyLLM::RefusalError` é falha do provider como as outras (não adianta repetir
no mesmo modelo; o modelo reserva pode assumir). O raciocínio dos turnos com
ferramentas volta íntegro sem nada do lado de cá.

### 1.16.10 — ferramentas em modo estrito

**O problema**

Os três providers aceitam ferramentas em modo estrito — o argumento que o
modelo escreve é restrito ao schema por decodificação com gramática, em vez de
apenas orientado por ele —, e a lib não tinha como pedir isso. A saída
estruturada já ia estrita (`strict` no `response_format` da OpenAI;
`output_config.format` da Anthropic e `responseJsonSchema` do Gemini são
estritos por natureza).

**A correção**

- `RubyLLM::Tool.strict` (e `strict?` na classe e na instância, que a
  instância pode sobrescrever) declara a ferramenta estrita. Sem declaração,
  nada muda.
- OpenAI: `strict: true` na função
  (https://developers.openai.com/api/docs/guides/function-calling#strict-mode).
- Anthropic: `strict: true` na ferramenta
  (https://platform.claude.com/docs/en/agents-and-tools/tool-use/strict-tool-use),
  e o `input_schema` vai sem o marcador `strict` que a lib escreve nos schemas
  que monta — a API o recusa numa ferramenta estrita.
- Gemini: o modo `VALIDATED` da chamada (`toolConfig.functionCallingConfig`,
  https://ai.google.dev/api/caching#Mode), que vale para a requisição inteira e
  não por função. Ele entra quando todas as ferramentas são estritas e a
  escolha é livre (`nil` ou `:auto`); uma ferramenta não estrita deixa o modo
  padrão, e uma escolha de ferramenta mantém o modo que pede. O cache
  explícito (`cachedContents`) guarda o modo junto das ferramentas, porque a
  requisição que o referencia não pode levar `toolConfig`.

**Ressalvas**

- O schema vai como foi declarado: cabe a quem declara a ferramenta estrita
  escrever um schema que o modo estrito do provider aceita (a OpenAI exige toda
  propriedade em `required` e `additionalProperties: false`; a Anthropic e o
  Gemini aceitam opcionais).
- A Anthropic compila todas as ferramentas estritas e a saída da requisição
  numa gramática só, com um teto interno não documentado além dos explícitos
  (20 ferramentas, 24 opcionais, 16 uniões); acima dele, recusa a requisição
  inteira com 400.

**Consumo no Chatwoot**

Quais ferramentas vão estritas, e o schema estrito de cada provider, é decisão
do produto (`Llm::StrictContract` e `Llm::StrictSchema`).

### 1.16.10 — preço por faixa de tamanho do prompt

Alguns modelos cobram mais quando o prompt passa de um tamanho (Claude Haiku
5.5 acima de 100 mil tokens, Gemini Pro acima de 200 mil, vários GPT acima de
272 mil), e o preço mais alto vale para a chamada inteira. O registro guardava
só a primeira faixa, e o custo dessas chamadas saía subestimado.

Um conjunto de preços pode ter `prompt_tiers`, cada uma com
`above_prompt_tokens` e os preços daquela faixa. `RubyLLM::Cost` escolhe a
faixa pelo `Tokens#prompt` da chamada (entrada + leitura + escrita de cache, a
regra dos três providers) e expõe em `#text_pricing` os preços aplicados.
Modelo sem faixa: nada muda. O `rake models` lê as faixas (`tiers`) do
models.dev. Detalhes em `docs/_advanced/models.md`.

### 1.16.11 — escrita no cache de 1 hora da Anthropic

A Anthropic grava o cache de prompt por 5 minutos (1,25x a entrada) ou por 1
hora (2x a entrada), e informa quanto da escrita foi para cada prazo
(`usage.cache_creation.ephemeral_1h_input_tokens`). A lib somava tudo em
`cache_creation_tokens` e precificava pelo preço de 5 minutos: a escrita de 1
hora saía subestimada.

- **Tokens**: `Tokens#cache_creation` continua sendo a escrita inteira (o que
  a API chama de `cache_creation_input_tokens`, e o que entra em
  `Tokens#prompt`). `Tokens#cache_creation_1h` (alias `cache_write_1h`) é a
  parte de 1 hora; nula quando a resposta não detalha a escrita. O parser da
  Anthropic preenche os dois, na resposta inteira e no streaming.
- **Preço**: `cache_write_1h_input_per_million` no registro (schema,
  `PricingTier`, `PricingCategory#cache_write_1h_input`, com `prompt_tiers` e
  `schedule`). Preenchido nos modelos Claude da página oficial de preços
  (https://platform.claude.com/docs/en/about-claude/pricing), Haiku 5.5 com a
  faixa acima de 100 mil tokens. O models.dev ainda não publica esse preço; o
  `rake models` lê `cost.cache_write_1h` quando publicar. Até lá, um refresh do
  registro apaga o valor e ele tem de ser reposto (a escrita de 1 hora volta a
  ser desconhecida, e não zero).
- **Custo**: `RubyLLM::Cost` ganha o componente `cache_write_1h` (a parte de 1
  hora pelo preço de 1 hora); `cache_write` passa a ser o resto da escrita, pelo
  preço de 5 minutos. Cada componente é um número de tokens vezes um preço, e
  o custo gravado de cada um se reproduz pelo preço gravado. Com tokens de 1
  hora e sem preço de 1 hora, o componente é `missing?` e o total, nulo.

### 1.16.11 — correções de ReDoS trazidas do upstream

As advisories CVE-2026-67987, 67989 e 67991 (regex de tempo polinomial no Ruby
3.1) só têm correção na linha 2.0 do upstream; aqui elas foram portadas:

- **67991** (`9d75b033`): o nome de ferramentas e agentes (`Tool#name`,
  `Agent.prompt_agent_path`) passa por `Utils.underscore`, com lookarounds de
  largura fixa no lugar da regex que voltava atrás.
- **67987** (`5e88411f`): sai a leitura de tags `<think>` do conteúdo, no
  caminho síncrono e no streaming. Nenhum provider suportado devolve raciocínio
  assim; ele vem dos campos próprios.
- **67989**: não foi portada na 1.16.11. Ela foi corrigida na 1.16.16.

O `bundler-audit` continua apontando as três, porque a base de advisories só
reconhece como corrigidas as versões a partir da 2.0.

### 1.16.12 — a atualização do registro mantém os preços que só ele tem

`Models.refresh!` trocava o preço inteiro de um modelo pelo do models.dev (ou o
da listagem do provider). Nenhuma das duas fontes publica tudo o que a página de
preços do provider publica: o models.dev não tem a escrita no cache de 1 hora
da Anthropic. Cada atualização apagava esse preço, gravado aqui a partir da
página oficial, e o custo das chamadas que o pagam virava desconhecido.

As fontes novas continuam vencendo todo preço que declaram; o que elas deixam de
fora fica com o valor dos registros (`Model::RegistryPrices`), pela mesma razão
por que um modelo que não apareceu na listagem é mantido. São dois registros, do
de menor ao de maior precedência: o `models.json` embarcado na gem, onde cada
versão grava os preços das páginas oficiais, e o registro em uso. Só o registro
em uso não bastaria: o Chatwoot publica o registro atualizado no Redis e atualiza
de novo a partir dele (`Llm::ModelRegistry`, diária), então um preço perdido
numa atualização anterior nunca voltaria.

### 1.16.13 — streaming: retentativa limpa e resposta estruturada parcial

**O stream retentado recomeça do zero.** A conexão repete o `POST` quando a
requisição falha por sobrecarga, 5xx, 429 ou timeout, e isso vale também para
um stream que já tinha começado: o `overloaded_error` que a Anthropic manda
como evento dentro de uma resposta 200, ou um timeout de leitura entre dois
pedaços. A nova tentativa usava o mesmo acumulador, o mesmo parser SSE e o
mesmo buffer da que falhou, e a mensagem saía com o começo da tentativa perdida
seguido da resposta inteira (`"HelHello world"`). Agora cada tentativa tem o
seu parser, o seu buffer e o seu acumulador, trocados pelo gancho de
retentativa que a própria requisição leva (`Streaming::RESTART`, chamado pelo
`retry_block` da conexão). Quem recebe os pedaços e já tinha recebido algum da
tentativa perdida recebe antes dos novos um pedaço de reinício
(`Chunk.restart`, `Chunk#restart?`), sem conteúdo: o que ele mostrou até ali
não vale mais.

**`RubyLLM::PartialJSON`.** Com `with_schema`, o texto que chega em stream é o
JSON da resposta, e o parse só acontece no fim. `PartialJSON.parse` lê um
prefixo desse JSON e devolve o que ele já diz: uma string mostra todo caractere
já completo (um escape ou um par surrogate cortado no fim aparece quando o
último caractere chega); um número, um literal ou uma chave só aparecem
inteiros. O que um prefixo mostra só cresce, o documento inteiro é lido como o
`JSON.parse` o lê, e um prefixo com que nenhum JSON começa levanta
`PartialJSON::ParseError`.

### 1.16.14 — o resultado de ferramenta que é erro

**O problema.** Uma ferramenta que não cumpriu o pedido -- recusou o argumento,
não achou o registro, o serviço caiu -- só tinha um jeito de dizer isso: o
texto do resultado. A Anthropic e o Bedrock têm um campo para a mensagem de
resultado dizer que é erro (`is_error` no bloco `tool_result`, `status` no
`toolResult` da Converse), e a lib nunca o mandava.

**O contrato.** A ferramenta devolve um `RubyLLM::Tool::ErrorResult` (o helper
`error_result`, ao lado do `halt`) com o conteúdo que o modelo lê. A lib não
interpreta o conteúdo nem conhece classe de quem a usa: a marca é o tipo do
retorno.

- `RubyLLM::Message.tool_result(tool_call_id:, result:)` monta a mensagem de
  resultado a partir do que a ferramenta devolveu: o conteúdo do `Halt`, o do
  `ErrorResult` com a marca, um `Content` como está, qualquer outro valor pelo
  `to_s`. O `Chat` a usa para as suas chamadas, e quem monta um resultado à mão
  (uma retomada) obtém a mesma mensagem.
- `Message#tool_error?` é a marca; `tool_error: true` só é aceito numa mensagem
  `:tool`, e um valor que não seja booleano levanta. Vai em `to_h` só quando
  marcada, e sobrevive à realocação dos anexos de resultado
  (`ToolResultAttachments`).

**Por provider.**

| Provider | Resultado marcado |
|---|---|
| Anthropic | `"is_error": true` no bloco `tool_result` |
| Bedrock (Converse) | `"status": "error"` no `toolResult`, para os modelos que a AWS documenta como aceitando o campo (Anthropic Claude e Amazon Nova); os demais leem o erro no conteúdo |
| OpenAI, Gemini e os compatíveis | sem campo para isso: o conteúdo já diz o erro, e nada muda |

No Bedrock, o campo é documentado como "only supported by Amazon Nova and
Anthropic Claude" models (referência `ToolResultBlock`). Nem a listagem de
modelos nem o registro dizem isso, então a lib lê do id do modelo o primeiro
segmento depois do prefixo de região -- o provider do modelo (`anthropic.`,
`amazon.nova`). Um ARN de inference profile não diz o provider, e não recebe o
campo.

**O que não muda.** Os erros que a própria lib monta continuam como eram
(`{ error: ... }` do argumento inválido e da ferramenta inexistente): os
callbacks `after_tool_result` os recebem nessa forma, e mudar o tipo quebraria
quem os lê. A persistência do ActiveRecord (`acts_as_message`) não tem coluna
para a marca, e uma conversa reidratada dali volta sem ela.

### 1.16.15 — os parâmetros das ferramentas em JSON Schema no Gemini

**O problema.** O Gemini recebia os parâmetros de cada ferramenta convertidos
para o subconjunto OpenAPI (`parameters`), que não tem objeto livre. Um
parâmetro declarado como objeto sem campos listados (`"type": "object"`, com ou
sem `additionalProperties`) virava um `OBJECT` sem propriedades, e o modelo só
conseguia preenchê-lo vazio: a chamada saía com `{}` no lugar do objeto, por
mais que o modelo tivesse decidido os valores.

**A correção.** Os modelos que leem JSON Schema -- os mesmos que já recebem o
esquema da resposta estruturada em `responseJsonSchema`, do Gemini 2.5 em
diante -- recebem os parâmetros como foram declarados, em
`parametersJsonSchema`. O critério é um só, `Chat#json_schema_supported?`, para
a resposta estruturada e para as ferramentas, no pedido e no cache explícito
(`cachedContents`). Os modelos anteriores continuam com o subconjunto OpenAPI.

### 1.16.16 — a detecção de modelos de transcrição da Mistral

**O problema.** `Mistral::Capabilities.capabilities_for` reconhecia os modelos de
transcrição com a regex `/voxtral.*transcribe/`. Em um identificador longo com
muitas ocorrências de `voxtral`, o `.*` faz a regex voltar atrás em tempo
polinomial. É a advisory CVE-2026-67989, que a 1.16.11 não portou.

**A correção.** A regex sai. `voxtral_followed_by?` acha a primeira ocorrência de
`voxtral` e procura a marca (`transcribe`) a partir do fim dela, em uma única
passada, sem voltar atrás. O resultado é o mesmo para os identificadores reais
(`voxtral-mini-transcribe-2507` é transcrição; `voxtral-small-latest` e
`mistral.voxtral-mini-3b-2507` não são).

O `bundler-audit` continua apontando as advisories de ReDoS, porque a base só as
reconhece como corrigidas nas versões a partir da 2.0.0.rc1.

### 1.16.17 — o saldo esgotado deixa de ser limite de requisições

**O problema.** `ErrorMiddleware` mapeava todo 429 para `RateLimitError`. O Gemini
responde 429 `RESOURCE_EXHAUSTED` quando o projeto atinge o limite de gastos ou os
créditos pré-pagos acabam, e a OpenAI responde 429 com o código `insufficient_quota`
quando a conta fica sem créditos. Quem usa a biblioteca tratava o erro como
transitório e repetia a chamada, que não tem como dar certo.

**A correção.** `Provider#billing_exhausted?(response)` diz se a resposta de erro
afirma que o dinheiro da conta acabou, qualquer que seja o status HTTP. O padrão é
`false`, e cada provedor só o sobrescreve com sinais que não se confundem com um
limite de requisições. `ErrorMiddleware` consulta esse método antes de olhar o
status e levanta `PaymentRequiredError`. O 402 que já existia continua igual.

| Provedor | Sinal |
|---|---|
| Gemini (e Vertex AI, que herda dele) | a mensagem diz `spending cap` ou `prepayment credits are depleted` |
| OpenAI (e os que herdam dela) | o código do erro é `insufficient_quota`, lido do corpo e não da mensagem |
| Anthropic | a mensagem diz `credit balance is too low` (vem como 400) |

A frase `You exceeded your current quota, please check your plan and billing details`
não conta. O Gemini a usa também nos limites por minuto do plano gratuito, e a
OpenAI na mensagem de `rate_limit_exceeded`. Um limite de requisições de verdade
continua `RateLimitError`. Os demais provedores seguem como estavam, porque não
há sinal que separe com segurança o saldo esgotado do limite de requisições.

### 1.16.18 — contagem de tokens de entrada

**O problema.** Quem monta um chat (modelo, instruções, ferramentas, schema e
mensagens) precisa saber, antes de enviar, quantos tokens de entrada a requisição
tem naquele modelo, para recusar uma configuração que não cabe no contexto.

**A API.**

- `RubyLLM::Chat#count_tokens` devolve um `Integer`: os tokens de entrada da
  requisição que o chat enviaria agora.
- `RubyLLM::Provider#count_tokens(messages, tools:, model:, schema: nil, tool_prefs: nil, thinking: nil, headers: {})`
  monta o payload, o envia pela conexão do provedor (mesmos cabeçalhos de
  autenticação, mesma URL base e mesmo mapeamento de erros da completion) e lê a
  contagem da resposta.
- Quem não tem endpoint de contagem levanta `RubyLLM::UnsupportedTokenCountError`
  (`Provider#counts_tokens?` é `false`). Nunca devolve `0` nem `nil`. Os provedores
  que herdam da OpenAI ou do Gemini (Azure, DeepSeek, GPUStack, Mistral, Ollama,
  OpenRouter, Perplexity, xAI, Vertex AI) também levantam, porque o endpoint não é
  o mesmo.
- Sem mensagem que não seja de sistema, levanta `ArgumentError`. O método conta o
  que recebe, e quem chama fornece o turno.

**Os endpoints.** O payload sai do mesmo `render_payload` da completion, sem
reescrever ferramentas, mensagens nem schema à mão.

| Provedor | Endpoint | Payload |
|---|---|---|
| Anthropic | `POST /v1/messages/count_tokens` | o payload do Messages, sem `max_tokens`, `stream` e `temperature` |
| Gemini | `POST /v1beta/models/{modelo}:countTokens` | `{generateContentRequest: {model: "models/{modelo}", ...corpo do generateContent}}`, com `systemInstruction`, `tools`, `toolConfig`, `contents` e `generationConfig` |
| OpenAI | `POST /v1/responses/input_tokens` | o payload do Chat Completions reescrito no formato Responses |

Na OpenAI, as mensagens de sistema viram `instructions`, as demais viram itens de
`input` (chamadas de ferramenta viram `function_call`, resultados viram
`function_call_output`), cada ferramenta sobe do `function` para o nível de cima, e
o schema vai em `text.format`. No Responses o `strict` vale `true` quando omitido,
e no Chat Completions vale `false`, então a ferramenta sempre leva `strict`
explícito. O raciocínio (`thinking`) da mensagem do assistente não é contado na
OpenAI, porque o Chat Completions não o devolve ao modelo no formato do Responses.
Áudio na entrada levanta `UnsupportedAttachmentError`, porque o Responses não o
aceita nesse campo.

### 1.16.19 — a conexão reaproveitada

**O problema.** O adaptador `net_http` do Faraday abre e fecha a conexão em volta de
cada pedido, então cada pedido a um modelo paga o DNS, o TCP e o TLS. Numa ligação
de voz esse tempo é silêncio que o contato ouve.

**A API.**

- `config.keep_alive_idle_seconds`, um número positivo. Ausente (o padrão), nada
  muda. Presente, a conexão fica aberta depois da resposta e o próximo pedido ao
  mesmo destino a usa, até ficar esse tempo parada.
- Só funciona com o `faraday_adapter` `net_http`. Outro adaptador junto levanta
  `RubyLLM::ConfigurationError`.
- `RubyLLM.close_idle_connections` fecha as conexões paradas, no encerramento do
  processo ou entre os testes.

**Como funciona.** `HttpConnectionPool` guarda as conexões paradas do processo por
destino (esquema, host, porta, proxy com as credenciais e opções de TLS). Ele não
sabe de contas nem de chaves, já que a chave vai no cabeçalho de cada pedido.
Ninguém espera por conexão. `PooledNetHttpAdapter` estende o adaptador do Faraday e
troca só a obtenção e a devolução da conexão.

- A conexão volta só depois de a resposta ser lida até o fim. Erro, prazo vencido,
  `throw` e `Thread#raise` a fecham.
- Só o conjunto decide se uma conexão parada ainda serve. Ele confere o tempo
  parada e o socket, consumindo o que o TLS tiver mandado (tíquetes de sessão). A
  conferência do `Net::HTTP` antes do envio é desligada na conexão reaproveitada,
  porque em versões como a 0.10 o `eof?` dela fica preso, sem prazo, num tíquete
  que chegue nesse intervalo.
- Quando o provedor fecha a conexão no instante do envio, o pedido é repetido uma
  vez, numa conexão nova. Vale só para conexão reaproveitada, sem nenhum byte de
  resposta e com erro de conexão fechada. Prazo vencido nunca se repete. Essa
  repetição não conta em `max_retries`.
- Um processo filho começa sem conexões e não fecha as do pai.
