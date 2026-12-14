#import "PythonEngine.h"
#import <JavaScriptCore/JavaScriptCore.h>
#include <Python/Python.h>

static BOOL (^progressHandler)(NSString *, NSString *);

static NSString *text(const char *utf8) { return [NSString stringWithUTF8String:utf8] ?: @""; }

/// js(code): runs JavaScript on its own, and returns what it printed with console.log.
static PyObject *atlas_js(PyObject *self, PyObject *args) {
    const char *code;
    if (!PyArg_ParseTuple(args, "s", &code)) return NULL;
    NSString *output = nil, *problem = nil;
    Py_BEGIN_ALLOW_THREADS
    @autoreleasepool {
        NSString *source = text(code);
        NSMutableArray<NSString *> *lines = [NSMutableArray array];
        JSContext *context = [[JSContext alloc] init];
        __block NSString *thrown = nil;
        context.exceptionHandler = ^(JSContext *c, JSValue *error) { thrown = [error toString] ?: @"unknown error"; };
        context[@"console"] = @{};
        context[@"console"][@"log"] = ^(JSValue *line) { [lines addObject:[line toString] ?: @""]; };
        [context evaluateScript:source];
        problem = thrown;
        output = [lines componentsJoinedByString:@"\n"];
    }
    Py_END_ALLOW_THREADS
    if (problem) { PyErr_SetString(PyExc_RuntimeError, problem.UTF8String); return NULL; }
    return PyUnicode_FromString(output.UTF8String);
}

/// progress(job, json): tells the app how far a job is. False means the user cancelled it.
static PyObject *atlas_progress(PyObject *self, PyObject *args) {
    const char *job, *json;
    if (!PyArg_ParseTuple(args, "ss", &job, &json)) return NULL;
    BOOL goOn = progressHandler ? progressHandler(text(job), text(json)) : YES;
    return PyBool_FromLong(goOn);
}

static PyMethodDef methods[] = {
    {"js", atlas_js, METH_VARARGS, NULL},
    {"progress", atlas_progress, METH_VARARGS, NULL},
    {NULL, NULL, 0, NULL},
};
static struct PyModuleDef module = {PyModuleDef_HEAD_INIT, "_atlas", NULL, -1, methods, NULL, NULL, NULL, NULL};
static PyObject *initModule(void) { return PyModule_Create(&module); }

static NSString *startProblem = nil;

static void startPython(void) {
    PyImport_AppendInittab("_atlas", initModule);

    PyPreConfig pre;
    PyPreConfig_InitIsolatedConfig(&pre);
    pre.utf8_mode = 1;
    PyStatus status = Py_PreInitialize(&pre);
    if (PyStatus_Exception(status)) { startProblem = text(status.err_msg ?: "preinit"); return; }

    PyConfig config;
    PyConfig_InitIsolatedConfig(&config);
    config.write_bytecode = 0;
    config.install_signal_handlers = 0;
    NSString *home = [NSBundle.mainBundle.resourcePath stringByAppendingPathComponent:@"python"];
    status = PyConfig_SetBytesString(&config, &config.home, home.UTF8String);
    // Python looks for its own parts next to the app's program file.
    if (!PyStatus_Exception(status)) status = PyConfig_SetBytesString(&config, &config.executable, NSBundle.mainBundle.executablePath.UTF8String);
    if (!PyStatus_Exception(status)) status = Py_InitializeFromConfig(&config);
    PyConfig_Clear(&config);
    if (PyStatus_Exception(status)) { startProblem = text(status.err_msg ?: "init"); return; }
    PyEval_SaveThread(); // let other threads use Python
}

static NSString *failure(NSString *message) {
    NSData *data = [NSJSONSerialization dataWithJSONObject:@{@"error": message} options:0 error:nil];
    return [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
}

@implementation PythonEngine

+ (BOOL (^)(NSString *, NSString *))onProgress { return progressHandler; }
+ (void)setOnProgress:(BOOL (^)(NSString *, NSString *))handler { progressHandler = [handler copy]; }

+ (NSString *)call:(NSString *)name json:(NSString *)json {
    static dispatch_once_t once;
    dispatch_once(&once, ^{ startPython(); });
    if (startProblem) return failure([@"Python: " stringByAppendingString:startProblem]);

    PyGILState_STATE gil = PyGILState_Ensure();
    NSString *answer = nil;
    PyObject *engine = PyImport_ImportModule("atlas_engine");
    PyObject *result = engine ? PyObject_CallMethod(engine, "call", "ss", name.UTF8String, json.UTF8String) : NULL;
    const char *utf8 = result ? PyUnicode_AsUTF8(result) : NULL;
    if (utf8) {
        answer = text(utf8);
    } else {
        PyObject *error = PyErr_GetRaisedException();
        PyObject *words = error ? PyObject_Repr(error) : NULL;
        const char *message = words ? PyUnicode_AsUTF8(words) : NULL;
        answer = failure(text(message ?: "Python failed"));
        Py_XDECREF(words);
        Py_XDECREF(error);
        PyErr_Clear();
    }
    Py_XDECREF(result);
    Py_XDECREF(engine);
    PyGILState_Release(gil);
    return answer;
}

@end
