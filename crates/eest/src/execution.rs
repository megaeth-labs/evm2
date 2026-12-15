use evm2::{BaseEvmTypes, Evm, InterpreterRunner};
use std::{error::Error, fmt, sync::Arc};

#[cfg(feature = "jit")]
use evm2_jit_runtime::{evm2_evm::JitInterpreterRunner, runtime::JitBackend};

/// EEST execution backend.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub enum ExecutionMode {
    /// Run through the evm2 interpreter.
    #[default]
    Interpreter,
    /// Run through the evm2 JIT runtime, falling back to the interpreter for unsupported code.
    #[cfg(feature = "jit")]
    Jit,
    /// Run through the evm2 AOT runtime, falling back to the interpreter for unsupported code.
    #[cfg(feature = "jit")]
    Aot,
}

#[cfg(feature = "jit")]
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(crate) enum CompiledMode {
    Jit,
    Aot,
}

#[cfg(feature = "jit")]
impl CompiledMode {
    #[inline]
    pub(crate) const fn execution_mode(self) -> ExecutionMode {
        match self {
            Self::Jit => ExecutionMode::Jit,
            Self::Aot => ExecutionMode::Aot,
        }
    }

    #[inline]
    pub(crate) const fn suffix(self) -> &'static str {
        match self {
            Self::Jit => "jit",
            Self::Aot => "aot",
        }
    }
}

#[derive(Clone, Debug)]
pub(crate) struct ExecutionResourceError(String);

impl fmt::Display for ExecutionResourceError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        write!(f, "jit runtime error: {}", self.0)
    }
}

impl Error for ExecutionResourceError {}

#[derive(Clone, Debug)]
pub(crate) struct ExecutionResources {
    runner: Option<Arc<dyn InterpreterRunner<BaseEvmTypes>>>,
    #[cfg(feature = "jit")]
    backend: Option<JitBackend>,
}

impl ExecutionResources {
    #[cfg(feature = "jit")]
    pub(crate) fn new(
        mode: ExecutionMode,
        runner: Option<Arc<dyn InterpreterRunner<BaseEvmTypes>>>,
    ) -> Result<Self, ExecutionResourceError> {
        let backend = match mode {
            _ if runner.is_some() => None,
            ExecutionMode::Interpreter => None,
            ExecutionMode::Jit | ExecutionMode::Aot => {
                let aot = mode == ExecutionMode::Aot;
                Some(crate::jit::make_backend(aot).map_err(ExecutionResourceError)?)
            }
        };
        Ok(Self { runner, backend })
    }

    #[cfg(not(feature = "jit"))]
    pub(crate) const fn new(
        mode: ExecutionMode,
        runner: Option<Arc<dyn InterpreterRunner<BaseEvmTypes>>>,
    ) -> Result<Self, ExecutionResourceError> {
        let _ = mode;
        Ok(Self { runner })
    }

    #[inline]
    pub(crate) fn configure_evm(&self, evm: &mut Evm<'_, BaseEvmTypes>) {
        if let Some(runner) = &self.runner {
            evm.set_shared_interpreter_runner(Arc::clone(runner));
        }
        #[cfg(feature = "jit")]
        if let Some(backend) = &self.backend {
            evm.set_interpreter_runner(JitInterpreterRunner::new(backend.clone()));
        }
    }

    /// Fails if a compilation failed or a frame fell back to the interpreter, since the test
    /// would then pass without exercising compiled code.
    #[cfg(feature = "jit")]
    pub(crate) fn check_compilations(&self) -> Result<(), ExecutionResourceError> {
        let Some(backend) = &self.backend else { return Ok(()) };
        let stats = backend.stats();
        let (failed, fallbacks) = (stats.compilations_failed, stats.interpreter_fallbacks);
        if failed == 0 && fallbacks == 0 {
            return Ok(());
        }
        Err(ExecutionResourceError(format!(
            "{failed} compilation(s) failed and {fallbacks} frame(s) fell back to the interpreter \
             in this run; rerun with RUST_LOG=warn for the cause"
        )))
    }

    #[cfg(not(feature = "jit"))]
    #[inline]
    pub(crate) const fn check_compilations(&self) -> Result<(), ExecutionResourceError> {
        let _ = self;
        Ok(())
    }

    #[cfg(feature = "jit")]
    pub(crate) fn print_runtime_stats(&self) {
        if let Some(backend) = &self.backend {
            let stats = backend.stats();
            println!(
                "Runtime backend: {} hits, {} misses, {} resident",
                stats.lookup_hits, stats.lookup_misses, stats.resident_entries,
            );
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use evm2::{
        Precompiles, SpecId,
        env::BlockEnvExt,
        ethereum::ethereum_tx_registry,
        evm::InMemoryDB,
        interpreter::{InstrStop, Interpreter},
    };

    #[derive(Debug)]
    struct DummyRunner;

    impl InterpreterRunner<BaseEvmTypes> for DummyRunner {
        fn run<'frame, 'host>(
            &self,
            _interpreter: &mut Interpreter<'frame, 'host, BaseEvmTypes>,
            _host: &mut Evm<'host, BaseEvmTypes>,
        ) -> Option<InstrStop> {
            None
        }
    }

    #[test]
    fn configure_evm_installs_custom_shared_runner() {
        let runner: Arc<dyn InterpreterRunner<BaseEvmTypes>> = Arc::new(DummyRunner);
        let resources =
            ExecutionResources::new(ExecutionMode::Interpreter, Some(Arc::clone(&runner))).unwrap();
        let mut evm = Evm::<BaseEvmTypes>::new(
            SpecId::CANCUN,
            BlockEnvExt::default(),
            ethereum_tx_registry(SpecId::CANCUN),
            InMemoryDB::default(),
            Precompiles::base(SpecId::CANCUN),
        );

        resources.configure_evm(&mut evm);
        let installed = evm.clear_interpreter_runner().expect("runner should be installed");
        assert!(Arc::ptr_eq(&installed, &runner));
    }
}
