#!/usr/bin/env python3
"""Converte as fontes de `/api/config` do OpenCode v2 no formato lido pelas guardas v1."""

import json
import sys
from copy import deepcopy
from typing import Any


def mesclar(base: dict[str, Any], nova: dict[str, Any]) -> dict[str, Any]:
    for chave, valor in nova.items():
        anterior = base.get(chave)
        if isinstance(anterior, dict) and isinstance(valor, dict):
            mesclar(anterior, valor)
        elif chave == "plugins" and isinstance(anterior, list) and isinstance(valor, list):
            base[chave] = list(dict.fromkeys([*anterior, *valor]))
        else:
            base[chave] = deepcopy(valor)
    return base


def slot_modelo(valor: Any) -> Any:
    if not isinstance(valor, dict):
        return valor
    provider = valor.get("providerID")
    modelo = valor.get("model") or valor.get("modelID")
    if not (provider and modelo):
        return valor
    variant = valor.get("variant")
    return f"{provider}/{modelo}#{variant}" if variant else f"{provider}/{modelo}"


def normalizar(fontes: Any) -> dict[str, Any]:
    if isinstance(fontes, dict):
        return fontes
    if not isinstance(fontes, list):
        raise TypeError("a API de configuração não devolveu objeto nem lista de fontes")

    resolvida: dict[str, Any] = {}
    for fonte in fontes:
        if isinstance(fonte, dict) and isinstance(fonte.get("info"), dict):
            mesclar(resolvida, fonte["info"])

    resolvida["model"] = slot_modelo(resolvida.get("model"))
    if "small_model" in resolvida:
        resolvida["small_model"] = slot_modelo(resolvida["small_model"])

    agentes = resolvida.pop("agents", resolvida.get("agent", {}))
    if isinstance(agentes, dict):
        for agente in agentes.values():
            if isinstance(agente, dict) and "model" in agente:
                agente["model"] = slot_modelo(agente["model"])
        resolvida["agent"] = agentes

    for plural, singular in (("providers", "provider"), ("commands", "command"), ("plugins", "plugin")):
        if plural in resolvida:
            resolvida[singular] = resolvida.pop(plural)

    mcp = resolvida.get("mcp")
    if isinstance(mcp, dict) and isinstance(mcp.get("servers"), dict):
        resolvida["mcp"] = mcp["servers"]
    return resolvida


if __name__ == "__main__":
    json.dump(normalizar(json.load(sys.stdin)), sys.stdout, ensure_ascii=False)
    sys.stdout.write("\n")
