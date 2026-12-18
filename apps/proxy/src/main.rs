mod logging;
mod runtime;

use std::{env, path::Path};

use anyhow::{Context, Result, bail, ensure};

fn print_help() {
    println!(
        "xbnode {}\n\n用法：\n  xbnode                     呼出管理菜单（需已安装；否则显示此帮助）\n  xbnode run   [--config FILE]   启动节点（缺省使用 {}）\n  xbnode check [--config FILE]   校验配置（缺省使用 {}）\n  xbnode --version | -V        显示版本\n  xbnode --help  | -h          显示此帮助",
        env!("CARGO_PKG_VERSION"),
        default_config_path().unwrap_or("<无>"),
        default_config_path().unwrap_or("<无>")
    );
}

fn default_config_path() -> Option<&'static str> {
    #[cfg(unix)]
    {
        Some("/etc/xbnode/xbnode.yaml")
    }
    #[cfg(not(unix))]
    {
        None
    }
}

fn open_menu_or_help() {
    #[cfg(unix)]
    {
        use std::io::IsTerminal;
        if std::io::stdin().is_terminal() {
            let admin = Path::new("/usr/local/bin/xbnode-admin");
            if admin.exists() {
                let mut command = std::process::Command::new(admin);
                let error = std::os::unix::process::CommandExt::exec(&mut command);
                eprintln!("无法启动管理菜单: {error}");
            }
        }
    }
    print_help();
}

#[tokio::main]
async fn main() -> Result<()> {
    let mut args = env::args_os().skip(1);
    let Some(command) = args.next() else {
        open_menu_or_help();
        return Ok(());
    };
    let command = command.to_string_lossy().into_owned();
    match command.as_str() {
        "--help" | "-h" => {
            print_help();
            return Ok(());
        }
        "--version" | "-V" => {
            println!("xbnode {}", env!("CARGO_PKG_VERSION"));
            return Ok(());
        }
        "run" | "check" => {}
        other => bail!("未知命令 {other:?}（可用：run、check；xbnode --help 查看用法）"),
    }
    let path = match args.next() {
        Some(argument) if argument == "--config" => args.next().context("缺少配置文件路径")?,
        Some(argument) => bail!("期望 --config FILE，实际收到 {:?}", argument),
        None => match default_config_path() {
            Some(path) => {
                ensure!(
                    Path::new(path).exists(),
                    "期望 --config FILE（默认配置 {path} 不存在）"
                );
                std::ffi::OsString::from(path)
            }
            None => bail!("期望 --config FILE"),
        },
    };
    ensure!(args.next().is_none(), "unexpected argument");
    let path = Path::new(&path);
    proxy_core::security::init_crypto();
    let config = proxy_config::load(path)?;
    logging::init(config.logging.level)?;
    let prepared = runtime::prepare(config, path)
        .await
        .with_context(|| format!("prepare {}", path.display()))?;
    if command == "check" {
        println!("configuration is valid");
        return Ok(());
    }
    ensure!(command == "run", "expected run or check");
    runtime::run(prepared).await
}
