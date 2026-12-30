#include "napi/native_api.h"
#include <multimedia/image_framework/image/pixelmap_native.h>
#include <cstdint>
#include <cstring>
#include <memory>
#include <string>

extern "C" {
struct Response {
    uint8_t* json;
    size_t jsonLen;
    uint8_t* bytes;
    size_t bytesLen;
    uint32_t width;
    uint32_t height;
};
struct Request {
    uint32_t page;
    uint32_t width;
    uint32_t action;
    int32_t offset;
    uint32_t caret;
    double x;
    double y;
};
static_assert(sizeof(Request) == 40);
static_assert(sizeof(Response) == 40);
Response studio_run(const uint8_t*, size_t, Request, const uint8_t*, size_t);
void studio_free(uint8_t*, size_t);
}

namespace {
struct Job {
    std::string source;
    std::string projectPath;
    Request request{};
    napi_async_work work = nullptr;
    napi_deferred deferred = nullptr;
    Response reply{};
    OH_PixelmapNative* page = nullptr;
    ~Job() {
        if (page) OH_PixelmapNative_Destroy(&page);
        studio_free(reply.json, reply.jsonLen);
        studio_free(reply.bytes, reply.bytesLen);
    }
};

// Create the Image Kit object on the async worker. Only the native wrapper
// crosses to the ArkTS thread. PDF data retains the ArrayBuffer ownership path.
void CreatePage(Job& job) {
    const auto& r = job.reply;
    if (!r.bytes || r.width == 0 || r.height == 0 || r.width > 2400 || r.height > 2400 ||
        r.bytesLen != static_cast<size_t>(r.width) * r.height * 4) return;
    OH_Pixelmap_InitializationOptions* opts = nullptr;
    if (OH_PixelmapInitializationOptions_Create(&opts) != IMAGE_SUCCESS || !opts) return;
    if (OH_PixelmapInitializationOptions_SetWidth(opts, r.width) == IMAGE_SUCCESS &&
        OH_PixelmapInitializationOptions_SetHeight(opts, r.height) == IMAGE_SUCCESS &&
        OH_PixelmapInitializationOptions_SetSrcPixelFormat(opts, PIXEL_FORMAT_RGBA_8888) == IMAGE_SUCCESS &&
        OH_PixelmapInitializationOptions_SetPixelFormat(opts, PIXEL_FORMAT_RGBA_8888) == IMAGE_SUCCESS &&
        OH_PixelmapInitializationOptions_SetAlphaType(opts, PIXELMAP_ALPHA_TYPE_PREMULTIPLIED) == IMAGE_SUCCESS &&
        OH_PixelmapInitializationOptions_SetEditable(opts, false) == IMAGE_SUCCESS) {
        if (OH_PixelmapNative_CreatePixelmap(r.bytes, r.bytesLen, opts, &job.page) != IMAGE_SUCCESS &&
            job.page) OH_PixelmapNative_Destroy(&job.page);
    }
    OH_PixelmapInitializationOptions_Release(opts);
}

void Execute(napi_env, void* state) {
    auto& job = *static_cast<Job*>(state);
    job.reply = studio_run(reinterpret_cast<const uint8_t*>(job.source.data()),
        job.source.size(), job.request,
        reinterpret_cast<const uint8_t*>(job.projectPath.data()), job.projectPath.size());
    if (job.reply.width > 0) {
        CreatePage(job);
        // Image Kit has its own backing store. Do not wait for JS garbage
        // collection to return the temporary Rust raster allocation.
        studio_free(job.reply.bytes, job.reply.bytesLen);
        job.reply.bytes = nullptr;
        job.reply.bytesLen = 0;
    }
}

void ReleaseBuffer(napi_env, void* data, void* hint) {
    studio_free(static_cast<uint8_t*>(data), reinterpret_cast<uintptr_t>(hint));
}

bool MakeBuffer(napi_env env, Response& reply, napi_value& result) {
    if (reply.bytesLen != 0 &&
        napi_create_external_arraybuffer(env, reply.bytes, reply.bytesLen, ReleaseBuffer,
            reinterpret_cast<void*>(reply.bytesLen), &result) == napi_ok) {
        // The JS ArrayBuffer now owns the Rust slice, including during async PDF writes.
        reply.bytes = nullptr;
        return true;
    }
    void* ptr = nullptr;
    if (napi_create_arraybuffer(env, reply.bytesLen, &ptr, &result) != napi_ok) return false;
    if (reply.bytesLen != 0) std::memcpy(ptr, reply.bytes, reply.bytesLen);
    return true;
}

void Reject(napi_env env, napi_deferred deferred) {
    napi_value text = nullptr;
    napi_value error = nullptr;
    napi_create_string_utf8(env, "无法完成排版任务", NAPI_AUTO_LENGTH, &text);
    napi_create_error(env, nullptr, text, &error);
    napi_reject_deferred(env, deferred, error);
}

void Complete(napi_env env, napi_status status, void* state) {
    std::unique_ptr<Job> job(static_cast<Job*>(state));
    auto& reply = job->reply;
    napi_value object = nullptr, meta = nullptr, buffer = nullptr, pixels = nullptr;
    if (status == napi_ok && reply.json && napi_create_object(env, &object) == napi_ok &&
        napi_create_string_utf8(env, reinterpret_cast<const char*>(reply.json), reply.jsonLen, &meta) == napi_ok &&
        (reply.width == 0 || (job->page &&
            OH_PixelmapNative_ConvertPixelmapNativeToNapi(env, job->page, &pixels) == IMAGE_SUCCESS &&
            pixels && napi_set_named_property(env, object, "pixels", pixels) == napi_ok)) &&
        MakeBuffer(env, reply, buffer) &&
        napi_set_named_property(env, object, "meta", meta) == napi_ok &&
        napi_set_named_property(env, object, "data", buffer) == napi_ok) {
        napi_resolve_deferred(env, job->deferred, object);
    } else {
        Reject(env, job->deferred);
    }
    napi_delete_async_work(env, job->work);
}

// Callers validate the UTF-8 byte count before allocating. N-API also
// writes a terminator which is not part of the Rust slice.
bool CopyUtf8(napi_env env, napi_value value, size_t length, std::string& out) {
    if (length == 0) return true;
    out.resize(length + 1);
    size_t written = 0;
    if (napi_get_value_string_utf8(env, value, out.data(), out.size(), &written) != napi_ok ||
        written != length) return false;
    out.resize(written);
    return true;
}

napi_value Process(napi_env env, napi_callback_info info) {
    size_t count = 9;
    napi_value args[9] = {};
    size_t length = 0;
    size_t archiveLength = 0;
    auto job = std::make_unique<Job>();
    auto& req = job->request;
    if (napi_get_cb_info(env, info, &count, args, nullptr, nullptr) != napi_ok || count != 9 ||
        napi_get_value_string_utf8(env, args[0], nullptr, 0, &length) != napi_ok ||
        napi_get_value_uint32(env, args[1], &req.page) != napi_ok ||
        napi_get_value_uint32(env, args[2], &req.width) != napi_ok ||
        napi_get_value_uint32(env, args[3], &req.action) != napi_ok ||
        napi_get_value_int32(env, args[4], &req.offset) != napi_ok ||
        napi_get_value_uint32(env, args[5], &req.caret) != napi_ok ||
        napi_get_value_double(env, args[6], &req.x) != napi_ok ||
        napi_get_value_double(env, args[7], &req.y) != napi_ok ||
        napi_get_value_string_utf8(env, args[8], nullptr, 0, &archiveLength) != napi_ok ||
        archiveLength > 4096) {
        napi_throw_type_error(env, nullptr, "参数无效");
        return nullptr;
    }
    if (length > 2 * 1024 * 1024) {
        napi_throw_range_error(env, nullptr, "源文件超过 2 MiB，无法排版");
        return nullptr;
    }
    if (!CopyUtf8(env, args[0], length, job->source) ||
        !CopyUtf8(env, args[8], archiveLength, job->projectPath)) {
        napi_throw_error(env, nullptr, "读取文稿参数失败");
        return nullptr;
    }
    napi_value promise = nullptr, resource = nullptr;
    if (napi_create_promise(env, &job->deferred, &promise) != napi_ok) {
        napi_throw_error(env, nullptr, "无法创建排版任务");
        return nullptr;
    }
    if (napi_create_string_utf8(env, "TypstLayout", NAPI_AUTO_LENGTH, &resource) != napi_ok ||
        napi_create_async_work(env, nullptr, resource, Execute, Complete, job.get(), &job->work) != napi_ok ||
        napi_queue_async_work(env, job->work) != napi_ok) {
        if (job->work) napi_delete_async_work(env, job->work);
        Reject(env, job->deferred);
    } else {
        job.release();
    }
    return promise;
}

napi_value Init(napi_env env, napi_value exports) {
    napi_property_descriptor props[] = {
        {"process", nullptr, Process, nullptr, nullptr, nullptr, napi_default, nullptr}
    };
    napi_define_properties(env, exports, 1, props);
    return exports;
}

napi_module module = {1, 0, nullptr, Init, "studio", nullptr, {nullptr}};
} // namespace

extern "C" __attribute__((constructor)) void RegisterStudio() {
    napi_module_register(&module);
}
