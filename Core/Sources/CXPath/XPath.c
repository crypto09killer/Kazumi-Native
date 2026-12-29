#include "CXPath.h"
#include <libxml/HTMLparser.h>
#include <libxml/xpath.h>
#include <stdlib.h>
#include <limits.h>

struct KZDocument {
    xmlDocPtr tree;
    xmlXPathContextPtr context;
};

static void quiet(void *ctx, xmlErrorPtr error) { (void)ctx; (void)error; }

KZDocument *kz_open(const void *bytes, size_t length) {
    if (bytes == NULL || length == 0 || length > INT_MAX) return NULL;
    KZDocument *doc = calloc(1, sizeof(KZDocument));
    if (!doc) return NULL;
    const int flags = HTML_PARSE_RECOVER | HTML_PARSE_NONET | HTML_PARSE_NOERROR |
        HTML_PARSE_NOWARNING | HTML_PARSE_COMPACT;
    doc->tree = htmlReadMemory(bytes, (int)length, NULL, "UTF-8", flags);
    if (!doc->tree) { free(doc); return NULL; }
    doc->context = xmlXPathNewContext(doc->tree);
    if (!doc->context) { xmlFreeDoc(doc->tree); free(doc); return NULL; }
    doc->context->error = quiet;
#ifdef LIBXML_HAS_XPATH_RESOURCE_LIMITS
    doc->context->opLimit = 3000000;
#endif
    return doc;
}

void kz_close(KZDocument *doc) {
    if (!doc) return;
    xmlXPathFreeContext(doc->context);
    xmlFreeDoc(doc->tree);
    free(doc);
}

int kz_valid(const char *expression) {
    if (!expression || !*expression) return 0;
    xmlXPathContextPtr context = xmlXPathNewContext(NULL);
    if (!context) return 0;
    context->error = quiet;
    xmlXPathCompExprPtr compiled = xmlXPathCtxtCompile(context, BAD_CAST expression);
    int ok = compiled != NULL;
    if (compiled) xmlXPathFreeCompExpr(compiled);
    xmlXPathFreeContext(context);
    return ok;
}

static xmlXPathObjectPtr evaluate(KZDocument *doc, KZNode *parent, const char *expression) {
    if (!doc || !expression || !*expression) return NULL;
    doc->context->node = parent ? (xmlNodePtr)parent : xmlDocGetRootElement(doc->tree);
#ifdef LIBXML_HAS_XPATH_RESOURCE_LIMITS
    doc->context->opCount = 0;
#endif
    return xmlXPathEvalExpression(BAD_CAST expression, doc->context);
}

KZList *kz_query(KZDocument *doc, KZNode *parent, const char *expression) {
    xmlXPathObjectPtr result = evaluate(doc, parent, expression);
    if (!result) return NULL;
    if (result->type != XPATH_NODESET) { xmlXPathFreeObject(result); return NULL; }
    return (KZList *)result;
}

int kz_count(KZList *list) {
    return list ? xmlXPathNodeSetGetLength(((xmlXPathObjectPtr)list)->nodesetval) : 0;
}

KZNode *kz_at(KZList *list, int index) {
    if (!list || index < 0 || index >= kz_count(list)) return NULL;
    xmlNodePtr node = ((xmlXPathObjectPtr)list)->nodesetval->nodeTab[index];
    // Namespace nodes are owned by the temporary result, not the document.
    if (!node || (node->type != XML_ELEMENT_NODE && node->type != XML_TEXT_NODE &&
                  node->type != XML_ATTRIBUTE_NODE && node->type != XML_CDATA_SECTION_NODE)) return NULL;
    return (KZNode *)node;
}

void kz_release(KZList *list) {
    if (list) xmlXPathFreeObject((xmlXPathObjectPtr)list);
}

// An XPath ending in a link attribute selects that value. Its label lives on
// the owning element. Return a borrowed node in the same document only.
KZNode *kz_link_element(KZNode *node) {
    if (!node) return NULL;
    xmlNodePtr n = (xmlNodePtr)node;
    if (n->type == XML_ATTRIBUTE_NODE &&
        (xmlStrEqual(n->name, BAD_CAST "href") || xmlStrEqual(n->name, BAD_CAST "data-href") ||
         xmlStrEqual(n->name, BAD_CAST "data-url"))) n = n->parent;
    return n && n->type == XML_ELEMENT_NODE ? (KZNode *)n : NULL;
}

char *kz_read(KZNode *node, const char *attribute) {
    if (!node) return NULL;
    xmlNodePtr n = (xmlNodePtr)node;
    if (attribute && n->type == XML_ELEMENT_NODE) return (char *)xmlGetProp(n, BAD_CAST attribute);
    if (attribute && n->type != XML_ATTRIBUTE_NODE) return NULL;
    return (char *)xmlNodeGetContent(n);
}

// Only leaf fields accept XPath strings. Lists still require document nodes.
// Copy the scalar before freeing the temporary XPath result.
int kz_value(KZDocument *doc, KZNode *parent, const char *expression, const char *attribute, char **out) {
    if (!out) return 0;
    *out = NULL;
    xmlXPathObjectPtr result = evaluate(doc, parent, expression);
    if (!result) return 0;
    int valid = 1;
    if (result->type == XPATH_STRING) {
        *out = (char *)xmlStrdup(result->stringval);
    } else if (result->type == XPATH_NODESET) {
        *out = kz_read(kz_at((KZList *)result, 0), attribute);
    } else {
        valid = 0;
    }
    xmlXPathFreeObject(result);
    return valid;
}

void kz_free(char *value) { if (value) xmlFree(value); }
