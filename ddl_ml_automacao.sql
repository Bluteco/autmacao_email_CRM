-- Extensões
CREATE EXTENSION IF NOT EXISTS vector;

-- Contas do Mercado Livre
CREATE TABLE IF NOT EXISTS ml_contas (
  conta              TEXT PRIMARY KEY,
  ativo              BOOLEAN NOT NULL DEFAULT TRUE,
  ml_user_id         BIGINT UNIQUE,
  ml_seller_id       BIGINT NOT NULL,
  ml_client_id       TEXT NOT NULL,
  ml_client_secret   TEXT NOT NULL,
  access_token       TEXT,
  refresh_token      TEXT,
  token_expira_em    TIMESTAMPTZ,
  timezone           TEXT NOT NULL DEFAULT 'America/Sao_Paulo',
  atualizado_em      TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  criado_em          TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_ml_contas_ativo ON ml_contas (ativo);
CREATE INDEX IF NOT EXISTS idx_ml_contas_user_id ON ml_contas (ml_user_id);

-- Regras de atendimento por conta
CREATE TABLE IF NOT EXISTS ml_regras_atendimento (
  conta                   TEXT PRIMARY KEY REFERENCES ml_contas(conta) ON DELETE CASCADE,
  hora_inicio             SMALLINT NOT NULL DEFAULT 8,
  hora_fim                SMALLINT NOT NULL DEFAULT 18,
  dias_semana_ativos      SMALLINT[] NOT NULL DEFAULT ARRAY[1,2,3,4,5],
  msg_fora_horario        TEXT NOT NULL,
  usa_aprovacao_humana    BOOLEAN NOT NULL DEFAULT TRUE,
  atualizado_em           TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- Feriados
CREATE TABLE IF NOT EXISTS ml_feriados (
  data_feriado   DATE PRIMARY KEY,
  descricao      TEXT,
  escopo         TEXT NOT NULL DEFAULT 'nacional' -- nacional|estadual|municipal|conta
);

-- Perguntas recebidas/processadas
CREATE TABLE IF NOT EXISTS ml_perguntas (
  id_pergunta      BIGINT PRIMARY KEY,
  conta            TEXT NOT NULL REFERENCES ml_contas(conta) ON DELETE RESTRICT,
  item_id          TEXT,
  seller_id        BIGINT,
  texto_pergunta   TEXT NOT NULL,
  status           TEXT NOT NULL CHECK (status IN (
                      'received','drafted','pending_approval','approved','answered','failed','ignored'
                    )),
  rascunho         TEXT,
  resposta_final   TEXT,
  tentativas       INTEGER NOT NULL DEFAULT 0,
  ultimo_erro      TEXT,
  origem_evento    JSONB,
  criado_em        TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  atualizado_em    TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  respondido_em    TIMESTAMPTZ
);

CREATE INDEX IF NOT EXISTS idx_ml_perguntas_conta_status ON ml_perguntas (conta, status);
CREATE INDEX IF NOT EXISTS idx_ml_perguntas_criado_em ON ml_perguntas (criado_em DESC);

-- Auditoria/logs de execução
CREATE TABLE IF NOT EXISTS ml_exec_logs (
  id               BIGSERIAL PRIMARY KEY,
  id_pergunta      BIGINT REFERENCES ml_perguntas(id_pergunta) ON DELETE CASCADE,
  conta            TEXT REFERENCES ml_contas(conta) ON DELETE SET NULL,
  etapa            TEXT NOT NULL,
  nivel            TEXT NOT NULL CHECK (nivel IN ('INFO','WARN','ERROR')),
  payload          JSONB,
  erro             TEXT,
  criado_em        TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_ml_exec_logs_pergunta ON ml_exec_logs (id_pergunta, criado_em DESC);
CREATE INDEX IF NOT EXISTS idx_ml_exec_logs_conta ON ml_exec_logs (conta, criado_em DESC);

-- Catálogo vetorial (RAG)
CREATE TABLE IF NOT EXISTS catalogo_produtos (
  id                 BIGSERIAL PRIMARY KEY,
  conta              TEXT NOT NULL REFERENCES ml_contas(conta) ON DELETE CASCADE,
  sku                TEXT,
  nome_produto       TEXT NOT NULL,
  descricao          TEXT,
  embedding          VECTOR(1536),
  atualizado_em      TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  UNIQUE(conta, sku)
);

CREATE INDEX IF NOT EXISTS idx_catalogo_conta ON catalogo_produtos (conta);

-- Fila de aprovações humanas (WhatsApp)
CREATE TABLE IF NOT EXISTS ml_aprovacoes (
  id                 BIGSERIAL PRIMARY KEY,
  id_pergunta        BIGINT NOT NULL REFERENCES ml_perguntas(id_pergunta) ON DELETE CASCADE,
  conta              TEXT NOT NULL REFERENCES ml_contas(conta) ON DELETE CASCADE,
  canal              TEXT NOT NULL DEFAULT 'whatsapp',
  destino            TEXT NOT NULL,
  mensagem_enviada   TEXT,
  resposta_recebida  TEXT,
  status             TEXT NOT NULL CHECK (status IN ('pending','approved','edited','rejected','expired')),
  expira_em          TIMESTAMPTZ,
  criado_em          TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  atualizado_em      TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_ml_aprovacoes_status ON ml_aprovacoes (status, criado_em DESC);

-- Trigger de updated_at
CREATE OR REPLACE FUNCTION set_updated_at()
RETURNS TRIGGER AS $$
BEGIN
  NEW.atualizado_em = NOW();
  RETURN NEW;
END;
$$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS trg_ml_perguntas_updated ON ml_perguntas;
CREATE TRIGGER trg_ml_perguntas_updated
BEFORE UPDATE ON ml_perguntas
FOR EACH ROW EXECUTE FUNCTION set_updated_at();

DROP TRIGGER IF EXISTS trg_ml_aprovacoes_updated ON ml_aprovacoes;
CREATE TRIGGER trg_ml_aprovacoes_updated
BEFORE UPDATE ON ml_aprovacoes
FOR EACH ROW EXECUTE FUNCTION set_updated_at();
