#!/usr/bin/env python3
"""dashboards.py - Writes Kibana's data view and dashboard into a running Kibana, so they live in git."""
import json
import urllib.request

KIBANA = "http://localhost:5601"
VIEW = "neon1-logs"


def post(path, body):
    request = urllib.request.Request(KIBANA + path, json.dumps(body).encode(),
                                     {"content-type": "application/json", "kbn-xsrf": "neon1"})
    with urllib.request.urlopen(request, timeout=60) as response:
        return json.load(response)


def lens(ident, title, series_type, split=None):
    """A count of events over time, or per log group."""
    columns = {"count": {"label": "Events", "dataType": "number", "operationType": "count", "isBucketed": False,
                         "sourceField": "___records___"}}
    order = []
    if split:
        columns["group"] = {"label": "Log group", "dataType": "string", "operationType": "terms", "isBucketed": True,
                            "sourceField": "group.keyword",
                            "params": {"size": 10, "orderBy": {"type": "column", "columnId": "count"},
                                       "orderDirection": "desc"}}
        order.append("group")
    if series_type != "bar_horizontal":
        columns["time"] = {"label": "@timestamp", "dataType": "date", "operationType": "date_histogram",
                           "isBucketed": True, "sourceField": "@timestamp", "params": {"interval": "auto"}}
        order.append("time")
    layer = {"layerId": "layer", "layerType": "data", "seriesType": series_type, "accessors": ["count"],
             "xAccessor": "time" if "time" in columns else "group"}
    if split and "time" in columns:
        layer["splitAccessor"] = "group"
    return {"type": "lens", "id": ident, "attributes": {
        "title": title, "visualizationType": "lnsXY",
        "state": {"datasourceStates": {"formBased": {"layers": {"layer": {"columns": columns,
                                                                          "columnOrder": order + ["count"]}}}},
                  "visualization": {"preferredSeriesType": series_type, "layers": [layer], "legend": {"isVisible": True}},
                  "query": {"query": "", "language": "kuery"}, "filters": []}},
        "references": [{"type": "index-pattern", "id": VIEW, "name": "indexpattern-datasource-layer-layer"}]}


def main():
    post("/api/data_views/data_view", {"override": True, "data_view": {
        "id": VIEW, "name": "neon1 logs", "title": "neon1-logs-*", "timeFieldName": "@timestamp"}})
    charts = [lens("neon1-over-time", "Events over time", "bar_stacked", split=True),
              lens("neon1-by-group", "Events by log group", "bar_horizontal", split=True)]
    for chart in charts:
        post(f"/api/saved_objects/lens/{chart['id']}?overwrite=true",
             {"attributes": chart["attributes"], "references": chart["references"]})
    panels, references = [], []
    for row, chart in enumerate(charts):
        panels.append({"type": "lens", "panelIndex": str(row), "panelRefName": f"panel_{row}",
                       "gridData": {"x": 0, "y": row * 15, "w": 48, "h": 15, "i": str(row)}, "embeddableConfig": {}})
        references.append({"type": "lens", "id": chart["id"], "name": f"{row}:panel_{row}"})
    post("/api/saved_objects/dashboard/neon1-logs?overwrite=true", {"attributes": {
        "title": "neon1 logs", "panelsJSON": json.dumps(panels), "timeRestore": True,
        "timeFrom": "now-90d", "timeTo": "now", "kibanaSavedObjectMeta": {"searchSourceJSON": "{}"}},
        "references": references})
    print(f"{KIBANA}/app/dashboards#/view/neon1-logs")


if __name__ == "__main__":
    main()
