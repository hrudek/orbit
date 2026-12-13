// Generated from docs/miniapp.schema.json by scripts/sync-schema.mjs. Do not edit.
export const manifestSchema = {
  "$schema": "https://json-schema.org/draft/2020-12/schema",
  "$id": "https://github.com/hrudek/orbit/docs/miniapp.schema.json",
  "title": "Orbit mini-app manifest",
  "description": "formatVersion 1. See docs/miniapp-format.md.",
  "type": "object",
  "additionalProperties": false,
  "required": [
    "formatVersion",
    "id",
    "name",
    "symbol",
    "tint",
    "version",
    "dataBindings",
    "layout",
    "widgets"
  ],
  "properties": {
    "formatVersion": {
      "const": 1
    },
    "id": {
      "type": "string",
      "pattern": "^[a-z0-9][a-z0-9-]{0,63}$"
    },
    "name": {
      "type": "string",
      "minLength": 1
    },
    "symbol": {
      "$ref": "#/$defs/symbolName"
    },
    "tint": {
      "$ref": "#/$defs/color"
    },
    "version": {
      "type": "integer",
      "minimum": 1
    },
    "summary": {
      "type": "string"
    },
    "dataBindings": {
      "type": "array",
      "uniqueItems": true,
      "items": {
        "$ref": "#/$defs/dataKey"
      }
    },
    "layout": {
      "$ref": "#/$defs/node"
    },
    "widgets": {
      "type": "object",
      "additionalProperties": false,
      "properties": {
        "systemSmall": {
          "$ref": "#/$defs/node"
        },
        "systemMedium": {
          "$ref": "#/$defs/node"
        },
        "systemLarge": {
          "$ref": "#/$defs/node"
        },
        "accessoryCircular": {
          "$ref": "#/$defs/node"
        },
        "accessoryRectangular": {
          "$ref": "#/$defs/node"
        },
        "accessoryInline": {
          "$ref": "#/$defs/node"
        }
      }
    }
  },
  "$defs": {
    "dataKey": {
      "enum": [
        "health.steps.today",
        "health.steps.goal",
        "health.steps.progress",
        "health.steps.updated",
        "date.now"
      ]
    },
    "numericKey": {
      "enum": [
        "health.steps.today",
        "health.steps.goal",
        "health.steps.progress"
      ]
    },
    "operand": {
      "description": "A number is a constant, a string is a numeric data key.",
      "oneOf": [
        {
          "type": "number"
        },
        {
          "$ref": "#/$defs/numericKey"
        }
      ]
    },
    "template": {
      "description": "Literal text; {key} or {key:format} inserts a data value; {{ and }} are literal braces.",
      "type": "string"
    },
    "symbolName": {
      "type": "string",
      "minLength": 1,
      "description": "An SF Symbol name."
    },
    "color": {
      "oneOf": [
        {
          "enum": [
            "tint",
            "primary",
            "secondary",
            "tertiary",
            "red",
            "orange",
            "yellow",
            "green",
            "mint",
            "teal",
            "cyan",
            "blue",
            "indigo",
            "purple",
            "pink",
            "brown",
            "gray",
            "white",
            "black"
          ]
        },
        {
          "type": "string",
          "pattern": "^#[0-9A-Fa-f]{6}$"
        }
      ]
    },
    "format": {
      "enum": [
        "plain",
        "number",
        "decimal",
        "percent",
        "time",
        "date",
        "weekday"
      ]
    },
    "textStyle": {
      "enum": [
        "largeTitle",
        "title",
        "title2",
        "title3",
        "headline",
        "subheadline",
        "body",
        "callout",
        "footnote",
        "caption",
        "caption2"
      ]
    },
    "weight": {
      "enum": [
        "regular",
        "medium",
        "semibold",
        "bold",
        "heavy",
        "black"
      ]
    },
    "alignment": {
      "enum": [
        "leading",
        "center",
        "trailing",
        "top",
        "bottom",
        "topLeading",
        "topTrailing",
        "bottomLeading",
        "bottomTrailing"
      ]
    },
    "length": {
      "type": "number",
      "minimum": 0
    },
    "node": {
      "oneOf": [
        {
          "$ref": "#/$defs/stack"
        },
        {
          "$ref": "#/$defs/text"
        },
        {
          "$ref": "#/$defs/number"
        },
        {
          "$ref": "#/$defs/meter"
        },
        {
          "$ref": "#/$defs/gauge"
        },
        {
          "$ref": "#/$defs/symbol"
        },
        {
          "$ref": "#/$defs/spacer"
        },
        {
          "$ref": "#/$defs/divider"
        }
      ]
    },
    "stack": {
      "type": "object",
      "additionalProperties": false,
      "required": [
        "type",
        "children"
      ],
      "properties": {
        "type": {
          "enum": [
            "vstack",
            "hstack",
            "zstack"
          ]
        },
        "children": {
          "type": "array",
          "items": {
            "$ref": "#/$defs/node"
          }
        },
        "spacing": {
          "$ref": "#/$defs/length"
        },
        "alignment": {
          "$ref": "#/$defs/alignment"
        },
        "padding": {
          "$ref": "#/$defs/length"
        },
        "color": {
          "$ref": "#/$defs/color"
        },
        "expand": {
          "type": "boolean"
        }
      }
    },
    "text": {
      "type": "object",
      "additionalProperties": false,
      "required": [
        "type",
        "text"
      ],
      "properties": {
        "type": {
          "const": "text"
        },
        "text": {
          "$ref": "#/$defs/template"
        },
        "style": {
          "$ref": "#/$defs/textStyle"
        },
        "weight": {
          "$ref": "#/$defs/weight"
        },
        "alignment": {
          "$ref": "#/$defs/alignment"
        },
        "lineLimit": {
          "type": "integer",
          "minimum": 1
        },
        "padding": {
          "$ref": "#/$defs/length"
        },
        "color": {
          "$ref": "#/$defs/color"
        },
        "expand": {
          "type": "boolean"
        }
      }
    },
    "number": {
      "type": "object",
      "additionalProperties": false,
      "required": [
        "type",
        "value"
      ],
      "properties": {
        "type": {
          "const": "number"
        },
        "value": {
          "$ref": "#/$defs/operand"
        },
        "format": {
          "$ref": "#/$defs/format"
        },
        "style": {
          "$ref": "#/$defs/textStyle"
        },
        "weight": {
          "$ref": "#/$defs/weight"
        },
        "padding": {
          "$ref": "#/$defs/length"
        },
        "color": {
          "$ref": "#/$defs/color"
        },
        "expand": {
          "type": "boolean"
        }
      }
    },
    "meter": {
      "type": "object",
      "additionalProperties": false,
      "required": [
        "type",
        "value",
        "goal"
      ],
      "properties": {
        "type": {
          "enum": [
            "ring",
            "progress"
          ]
        },
        "value": {
          "$ref": "#/$defs/operand"
        },
        "goal": {
          "$ref": "#/$defs/operand"
        },
        "lineWidth": {
          "$ref": "#/$defs/length",
          "description": "ring only"
        },
        "size": {
          "$ref": "#/$defs/length",
          "description": "ring only"
        },
        "padding": {
          "$ref": "#/$defs/length"
        },
        "color": {
          "$ref": "#/$defs/color"
        },
        "expand": {
          "type": "boolean"
        }
      }
    },
    "gauge": {
      "type": "object",
      "additionalProperties": false,
      "required": [
        "type",
        "value",
        "goal"
      ],
      "properties": {
        "type": {
          "const": "gauge"
        },
        "value": {
          "$ref": "#/$defs/operand"
        },
        "goal": {
          "$ref": "#/$defs/operand"
        },
        "text": {
          "$ref": "#/$defs/template"
        },
        "symbol": {
          "$ref": "#/$defs/symbolName"
        },
        "padding": {
          "$ref": "#/$defs/length"
        },
        "color": {
          "$ref": "#/$defs/color"
        },
        "expand": {
          "type": "boolean"
        }
      }
    },
    "symbol": {
      "type": "object",
      "additionalProperties": false,
      "required": [
        "type",
        "name"
      ],
      "properties": {
        "type": {
          "const": "symbol"
        },
        "name": {
          "$ref": "#/$defs/symbolName"
        },
        "style": {
          "$ref": "#/$defs/textStyle"
        },
        "size": {
          "$ref": "#/$defs/length"
        },
        "padding": {
          "$ref": "#/$defs/length"
        },
        "color": {
          "$ref": "#/$defs/color"
        },
        "expand": {
          "type": "boolean"
        }
      }
    },
    "spacer": {
      "type": "object",
      "additionalProperties": false,
      "required": [
        "type"
      ],
      "properties": {
        "type": {
          "const": "spacer"
        },
        "minLength": {
          "$ref": "#/$defs/length"
        },
        "padding": {
          "$ref": "#/$defs/length"
        },
        "color": {
          "$ref": "#/$defs/color"
        },
        "expand": {
          "type": "boolean"
        }
      }
    },
    "divider": {
      "type": "object",
      "additionalProperties": false,
      "required": [
        "type"
      ],
      "properties": {
        "type": {
          "const": "divider"
        },
        "padding": {
          "$ref": "#/$defs/length"
        },
        "color": {
          "$ref": "#/$defs/color"
        },
        "expand": {
          "type": "boolean"
        }
      }
    }
  }
} as const;
