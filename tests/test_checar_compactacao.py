import importlib.util
import tempfile
import unittest
from datetime import datetime
from pathlib import Path
from unittest.mock import patch


RAIZ = Path(__file__).resolve().parents[1]
SPEC = importlib.util.spec_from_file_location(
    "checar_compactacao", RAIZ / "checar-compactacao.py"
)
MODULO = importlib.util.module_from_spec(SPEC)
assert SPEC.loader is not None
SPEC.loader.exec_module(MODULO)


def instante(iso):
    return int(datetime.fromisoformat(iso.replace("Z", "+00:00")).timestamp() * 1000)


def resumo(message_id, quando, texto="conteúdo", modelo="compactor/qwen35-9b"):
    return {
        "id": message_id,
        "criado": quando,
        "tempo": {"completed": quando},
        "texto": texto,
        "modelo": modelo,
    }


class HerancaPorLinhaTest(unittest.TestCase):
    def test_copia_literal(self):
        self.assertEqual(MODULO.heranca_por_linha("A\nB", "A\nB"), 1.0)

    def test_heranca_parcial_normaliza_espacos_e_ignora_vazias(self):
        taxa = MODULO.heranca_por_linha(" A \n\nB\nC", "A\nC\nD")
        self.assertAlmostEqual(taxa, 2 / 3)

    def test_resumo_novo_vazio_nao_herda(self):
        self.assertEqual(MODULO.heranca_por_linha(" \n", "A"), 0.0)


class ResumoEmInglesTest(unittest.TestCase):
    def test_titulo_e_corpo_em_ingles(self):
        self.assertTrue(MODULO.resumo_em_ingles("## Objective\n- Port the J stage to C# and open the PR"))

    def test_titulo_em_ingles_depois_de_marca_de_raciocinio(self):
        self.assertTrue(MODULO.resumo_em_ingles("<think></think>\n\n## Objective\n- Finish the port of the module"))

    def test_cabecalhos_da_v2_com_corpo_em_portugues_passa(self):
        texto = ("## Objective\n- Portar os módulos de avaliação para C# e abrir o PR na `develop`.\n"
                 "## Work State\n### Completed\n- Commit, push e PR #1 mergeado na `develop`.")
        self.assertFalse(MODULO.resumo_em_ingles(texto))

    def test_codigo_em_crase_nao_conta_como_ingles(self):
        self.assertFalse(MODULO.resumo_em_ingles("## Objective\n- Portar `the and to of is with for` para C#."))

    def test_titulo_em_portugues_passa(self):
        self.assertFalse(MODULO.resumo_em_ingles("## Objetivo\n- Objective: citar o termo"))

    def test_vazio_nao_e_ingles(self):
        self.assertFalse(MODULO.resumo_em_ingles(""))


class EventosDaGuardaTest(unittest.TestCase):
    def test_le_id_modelo_e_preserva_linha_legada(self):
        linhas = (
            "2026-09-20T10:00:00.000Z [guarda-copia-resumo] ses_a: "
            "message=msg_2 model=compactor/qwen35-9b herança 80% — resumo novo\n"
            "2026-09-20T10:01:00.000Z [guarda-copia-resumo] ses_a: "
            "herança 70% — resumo novo\n"
        )
        with tempfile.TemporaryDirectory() as pasta:
            log = Path(pasta) / "guarda.log"
            log.write_text(linhas, encoding="utf-8")
            with patch.object(MODULO, "LOG_GUARDA", log):
                eventos = MODULO.eventos_da_guarda({"ses_a"})["ses_a"]
        self.assertEqual(eventos[0]["message_id"], "msg_2")
        self.assertEqual(eventos[0]["modelo"], "compactor/qwen35-9b")
        self.assertIsNone(eventos[1]["message_id"])
        self.assertIsNone(eventos[1]["modelo"])


class MescladosDoDeltaTest(unittest.TestCase):
    def test_le_heranca_com_casa_decimal_e_ignora_linha_sem_merge(self):
        linhas = (
            "2026-10-07T10:00:00.000Z [resumo-delta] ses_a: message=msg_3 herança_delta=42.0% "
            "unidades=[proximo passo] delta=120 resumo=4000 anterior=3990 chars\n"
            "2026-10-07T10:05:00.000Z [resumo-delta] ses_a: message=msg_4 herança_delta=89.7% "
            "falha no merge, delta anexado: x\n"
            "2026-10-07T10:06:00.000Z [resumo-delta] ses_a: anterior com títulos em inglês — "
            "pedido inteiro, para a reescrita normalizar\n"
        )
        with tempfile.TemporaryDirectory() as pasta:
            log = Path(pasta) / "resumo-delta.log"
            log.write_text(linhas, encoding="utf-8")
            with patch.object(MODULO, "LOG_DELTA", log):
                mesclados = MODULO.mesclados_do_delta()
        self.assertEqual(set(mesclados), {"msg_3", "msg_4"})
        self.assertAlmostEqual(mesclados["msg_3"], 0.42)
        self.assertAlmostEqual(mesclados["msg_4"], 0.897)

    def test_log_ausente_nao_marca_nada(self):
        with patch.object(MODULO, "LOG_DELTA", Path("/nao/existe/resumo-delta.log")):
            self.assertEqual(MODULO.mesclados_do_delta(), {})


class CoberturaDaGuardaTest(unittest.TestCase):
    def test_id_exato_dispensa_heuristica_de_tempo(self):
        base = instante("2026-09-20T10:00:00Z")
        sessoes = {"ses_a": [resumo("msg_1", base - 1), resumo("msg_2", base + 600_000)]}
        eventos = {
            "ses_a": [
                {"instante": base, "message_id": "msg_2", "modelo": "compactor/qwen35-9b"}
            ]
        }
        self.assertEqual(MODULO.cobertura_da_guarda(sessoes, eventos), (1, 1, []))

    def test_evento_ausente_e_reportado_com_id(self):
        base = instante("2026-09-20T10:00:00Z")
        sessoes = {
            "ses_a": [resumo("a1", base - 1), resumo("a2", base + 1)],
            "ses_b": [resumo("b1", base - 1), resumo("b2", base + 2)],
        }
        eventos = {
            "ses_a": [
                {"instante": base, "message_id": "a2", "modelo": "compactor/qwen35-9b"}
            ]
        }
        observadas, elegiveis, ausentes = MODULO.cobertura_da_guarda(sessoes, eventos)
        self.assertEqual((observadas, elegiveis), (1, 2))
        self.assertEqual(ausentes[0][0], "ses_b")
        self.assertEqual(ausentes[0][3], "b2")

    def test_logs_legados_casam_compactacoes_proximas_uma_a_uma(self):
        base = instante("2026-09-20T10:00:00Z")
        sessoes = {
            "ses_a": [
                resumo("m1", base - 1),
                resumo("m2", base + 1_100),
                resumo("m3", base + 2_900),
            ]
        }
        eventos = {
            "ses_a": [
                {"instante": base + 1_000, "message_id": None, "modelo": None},
                {"instante": base + 3_000, "message_id": None, "modelo": None},
            ]
        }
        self.assertEqual(MODULO.cobertura_da_guarda(sessoes, eventos), (2, 2, []))


if __name__ == "__main__":
    unittest.main()
