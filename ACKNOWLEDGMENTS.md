# Acknowledgments & Architectural Lineage

The architecture of Schild TCB is built upon the fundamental principles of microkernel design, formal verification, and information-flow security established by the pioneers of this field. The author expresses deep gratitude to the researchers whose years of work made systems with mathematically provable reliability possible.

## Microkernel Architecture and seL4

*   Jochen Liedtke: for formulating the principle of microkernel minimality and proving that strict isolation and fast inter-process communication (IPC) are compatible in practice.
*   Kevin Elphinstone: for the system architecture of the seL4 kernel, the deterministic memory management model (Untyped Memory), and the concept of moving drivers to user space.
*   Gerwin Klein: for leading the machine-checked proof of seL4's functional correctness in Isabelle/HOL, setting the gold standard for formal verification of system software.
*   Gernot Heiser: for developing the Trustworthy Systems ecosystem and transforming verified microkernels from an academic research project into an industrial security standard.

## Information Flow and Security Proofs

*   Toby Murray: for leading the first machine-checked proof of information flow security for seL4, which directly influences the MLS policy architecture in this project.
*   June Andronick: for her foundational contributions to the seL4 verification project, including integrity proofs and ecosystem development.
*   Thomas Sewell: for the critical work on binary verification of seL4, extending the proof from C source code to the compiled binary.

## SPARK and Formal Verification Tools

*   Bernard Carré and Trevor Jennings: for creating the original SPARK language at the University of Southampton, which laid the foundation for the technology used to verify the user-space core of this project.
*   Claire Dross (AdaCore): for her ongoing work on advancing formal verification in modern SPARK, making automated proofs more accessible for complex system components.

## Lineage

The Schild TCB project aims to continue this engineering lineage at the user-space level, complementing the mathematically proven seL4 kernel with a formally verified security policy layer in Ada/SPARK.
