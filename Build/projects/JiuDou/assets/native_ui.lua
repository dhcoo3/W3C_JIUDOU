-- War3 按固定的 MPQ 路径读取这些贴图。只在 xlik 解析项目资源时声明，
-- 游戏内用 war3mapSkin.txt、W3I 和控件中的实际路径，不用这些导入别名。
if type(rawget(_G, "GO_ASSETS_ALL")) == "function" then
    local root = "projects/JiuDou/assets/ui/"
    local manifest = assert(io.open(root .. "native.json", "rb"))
    local groups = json.decode(manifest:read("*a"))
    manifest:close()

    local imported, count = {}, 0
    local loading
    for _, group in ipairs(groups) do
        assert(group.from:match("^[%w_-]+$") and (group.to == "." or group.to:match("^[%w_-][%w_/-]*$")),
            "Invalid native UI directory")
        local prefix = group.to == "." and "" or group.to .. "/"
        for _, file in ipairs(group.files) do
            local ext = assert(file:match("^[%w_-]+%.(%w+)$"), file)
            assert(ext == "blp" or ext == "mdx", file)
            local src = group.from .. "/" .. file
            local dst = prefix .. file
            assert(not imported[dst:lower()], "Duplicate native UI asset: " .. dst)
            imported[dst:lower()] = true
            local f = assert(io.open(root .. src, "rb"))
            local magic = f:read(4)
            if dst == "UI/loading/LoadingScreen.mdx" then loading = f:read("*a") end
            f:close()
            assert(magic == (ext == "blp" and "BLP1" or "MDLX"), src)

            -- xlik 的源路径和目标别名都以 war3mapImage / war3mapModel 为基准。
            -- 各退一级分别到项目 assets 和包内资源根目录，文件名保持原样。
            local declare = ext == "blp" and assets_image or assets_model
            declare("../ui/" .. src, "../" .. dst)
            count = count + 1
        end
    end
    -- W3I 的载入模型直接按文件名从包根目录读图。
    local texture = "map-loading-forest-v1.blp"
    assert(loading and loading:find(texture .. "\0", 1, true) and imported[texture],
        "Check LoadingScreen.mdx and the native UI manifest")
    print("[native-ui] " .. count .. " files")
end
