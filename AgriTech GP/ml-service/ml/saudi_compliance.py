"""
Saudi agricultural compliance (Y.3172 Policy node).

Implements the safety / exclusion rules from official sources:
- Agriculture Law & implementing regulations (Article 47, Umm Al-Qura)
- MEWA rules library
- Known prohibited / invasive species blocklist

Applied before arid re-ranking and before results reach the user.
"""

from __future__ import annotations

from typing import Any, Dict, List, Tuple

# Crops the ML models are trained to recommend (permitted set for this app).
ALLOWED_CROPS = frozenset({"wheat", "barley", "corn", "tomato", "sorghum"})

# Hard blocklist: prohibited or invasive plants (names / aliases → reason). 

EXCLUDED_PLANTS: Dict[str, str] = {
    "tobacco": "Prohibited in KSA (Nicotiana spp.)",
    "nicotiana": "Prohibited in KSA (Nicotiana spp.)",
    "nicotiana tabacum": "Prohibited in KSA (Nicotiana spp.)",
    "nicotiana glauca": "Invasive species — blue tobacco (Nicotiana glauca)",
    "blue tobacco": "Invasive species — blue tobacco (Nicotiana glauca)",
    "prosopis juliflora": "Invasive species — mesquite (Prosopis juliflora)",
    "mesquite": "Invasive species — mesquite (Prosopis juliflora)",
    "prosopis": "Invasive species — mesquite (Prosopis spp.)",
    "argemone ochroleuca": "Invasive species — yellow argemone (Argemone ochroleuca)",
    "argemone": "Invasive species — argemone (Argemone spp.)",
    "yellow argemone": "Invasive species — yellow argemone (Argemone ochroleuca)",
}

# Official reference links for the Knowledge Base (non-exhaustive).
OFFICIAL_SOURCES: List[Dict[str, str]] = [
    {
        "title": "Saudi Agriculture Law — BOE",
        "url": "https://laws.boe.gov.sa/BoeLaws/Laws/LawDetails/d113fa79-5ad8-42b1-9955-acfb00a2c7ed/1",
        "use": "Agriculture sector regulation and plant wealth",
    },
    {
        "title": "Implementing Regulations — Article 47 (Umm Al-Qura)",
        "url": "https://uqn.gov.sa/details?p=20060",
        "use": "Prohibited / invasive plant trade, cultivation, transport",
    },
    {
        "title": "MEWA Rules Library",
        "url": "https://www.mewa.gov.sa/en/InformationCenter/DocsCenter/RulesLibrary/Pages/default.aspx",
        "use": "Published MEWA regulations",
    },
    {
        "title": "Implementing Regulations of the Agriculture Law (PDF)",
        "url": "https://www.mewa.gov.sa/en/InformationCenter/DocsCenter/RulesLibrary/Docs/Implementing%20Regulations%20of%20The%20Agriculture%20Law.pdf",
        "use": "Primary document for plant wealth rules",
    },
]


def _normalize(name: str) -> str:
    return " ".join(str(name or "").lower().strip().split())


def exclusion_reason(crop_name: str) -> str | None:
    """Return exclusion reason if crop is blocked, else None."""
    key = _normalize(crop_name)
    if not key:
        return None
    if key in EXCLUDED_PLANTS:
        return EXCLUDED_PLANTS[key]
    for blocked, reason in EXCLUDED_PLANTS.items():
        if blocked in key or key in blocked:
            return reason
    return None


def apply_compliance_exclusion(
    items: List[Dict[str, Any]],
) -> Tuple[List[Dict[str, Any]], Dict[str, Any]]:
    """
    Step 3–4 of the compliance decision flow: filter blocklist + allowlist.
    Drops excluded crops; tags survivors as compliance_checked.
    """
    kept: List[Dict[str, Any]] = []
    removed: List[Dict[str, str]] = []

    for item in items:
        crop = str(item.get("crop", ""))
        norm = _normalize(crop)
        reason = exclusion_reason(crop)
        if reason:
            removed.append({"crop": crop, "reason": reason})
            continue
        if norm not in ALLOWED_CROPS:
            removed.append(
                {
                    "crop": crop,
                    "reason": "Not in the permitted recommendation set for this application",
                }
            )
            continue
        kept.append({**item, "compliance_checked": True})

    summary = {
        "applied": True,
        "rule": "Saudi exclusion + permitted crop allowlist (before ranking display)",
        "allowed_crops": sorted(ALLOWED_CROPS),
        "excluded_count": len(removed),
        "excluded": removed,
        "official_sources": OFFICIAL_SOURCES,
        "article_47_summary": (
            "Trade, cultivation, or transport is prohibited when a plant harms biodiversity, "
            "spreads pests, is invasive, is toxic/narcotic, or is unsuitable for the agricultural system."
        ),
    }
    return kept, summary


def compliance_catalog() -> Dict[str, Any]:
    """Public compliance metadata for /ml/compliance and report citations."""
    return {
        "allowed_crops": sorted(ALLOWED_CROPS),
        "excluded_plants": [
            {"name": k, "reason": v} for k, v in sorted(EXCLUDED_PLANTS.items())
        ],
        "official_sources": OFFICIAL_SOURCES,
        "source_priority": [
            "Saudi laws and official regulations",
            "MEWA",
            "BOE (Council of Experts)",
            "Umm Al-Qura",
            "Other competent Saudi government bodies",
        ],
        "note": (
            "If official proof for a plant is insufficient, status is treated as unverified — "
            "this app only recommends the trained permitted crop set."
        ),
    }
