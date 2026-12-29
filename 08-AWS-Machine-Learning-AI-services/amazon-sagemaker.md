# Machine Learning Lifecycle and Amazon SageMaker

**Machine learning (ML)** means a computer learns from examples, not from rules that you write. **Amazon SageMaker AI** is the AWS service to **build, train and deploy** your own ML model.

Related notes: [aws-ai-services.md](aws-ai-services.md) (ready-made AI, no training needed)

Checked against the AWS documentation in December 2026. Some features on the slides are now closed to new customers. They are marked below.

## Contents

- [1. The idea in simple words](#1-the-idea-in-simple-words)
- [2. The ML lifecycle](#2-the-ml-lifecycle)
- [3. Important words](#3-important-words)
- [4. What is SageMaker AI?](#4-what-is-sagemaker-ai)
- [5. SageMaker features on the slide](#5-sagemaker-features-on-the-slide)
- [6. Studio and notebook instances](#6-studio-and-notebook-instances)
- [7. Autopilot and Canvas](#7-autopilot-and-canvas)
- [8. Training and tuning](#8-training-and-tuning)
- [9. Deployment](#9-deployment)
- [10. Shadow testing](#10-shadow-testing)
- [11. Pipelines](#11-pipelines)
- [12. Closed to new customers](#12-closed-to-new-customers)
- [13. Production example](#13-production-example)
- [14. Common problems](#14-common-problems)
- [15. Quick revision](#15-quick-revision)
- [References](#references)

## 1. The idea in simple words

You show a child many pictures: "this is a circle", "this is a star". Later the child sees a **new** star, and knows what it is. ML works in the same way.

| Teaching a child | Machine learning |
|---|---|
| Pictures with names | **Labelled data** |
| Lessons | **Training** |
| A test with new pictures | **Test data** |
| "I'm 95% sure it's a square" | **Prediction and confidence** |
| More lessons after a bad test | **Tuning, and more data** |
| Using it in real life | **Deployment and inference** |

This is **supervised learning**, because every example has the correct answer.

## 2. The ML lifecycle

```text
Labelled data ─> Train ─> Test ──OK──> Deploy ─> App sends a request, gets an answer
                   ▲        │
                   └─NOT OK─┘
        (better features, tuning, more data)
```

1. **Collect and label data.** In the slide, each shape has a name: circle, star, heart.
2. **Develop** a model: choose an algorithm.
3. **Train** it with the labelled data.
4. **Test** it with data that it has **never seen**.
5. **Not good enough?** Improve it, and train again.
6. **Good enough?** Deploy it.
7. The app sends a new shape (an **inference request**), and the model answers "star".
8. **Watch it** in production, and train again when the world changes.

**The test in the slide**

| Test shape | Prediction | Confidence | Result |
|---|---|---|---|
| Rotated square | square | 95% | OK |
| Triangle | triangle | 99% | OK |
| Cross | square | 47% | **Not OK** |

Why did the cross fail? There is **no cross in the training data**. The model can answer only with names it has learned, so it chose the nearest one. The fix is to add crosses with the label "cross". Tuning alone won't fix it.

> High confidence doesn't always mean correct. Compare the predictions with the real answers.

## 3. Important words

| Word | Meaning | Example |
|---|---|---|
| **Algorithm** | The method used to learn | XGBoost |
| **Model** | The result of the training | A file in S3 |
| **Feature** | An input that helps the model decide | Number of corners |
| **Feature engineering** | Making better inputs | "Days since the last order", made from a date |
| **Hyperparameter** | A setting that **you** choose before training | Learning speed |
| **Data augmentation** | Making more examples from the ones you have | Rotate or flip a picture |
| **Inference** | Using the trained model | "What is this shape?" |
| **Overfitting** | It remembers the training data, but fails with new data | A student who only remembers old answers |
| **Drift** | Real data changes, so the model gets worse | Shopping habits change after a festival |
| **MLOps** | DevOps for ML: automate training, testing and deployment | A pipeline |

## 4. What is SageMaker AI?

Without it, you set up GPU servers, install the software, copy the data, train, build an API and scale it. SageMaker AI manages the servers. You bring the data and the code.

**Two similar names**

| Name | What it is |
|---|---|
| **Amazon SageMaker AI** | The ML service in these slides. It was called "Amazon SageMaker" until December 3, 2024 |
| **Amazon SageMaker** | Now a bigger platform for data, analytics and AI. SageMaker AI is one part of it |

Old names in commands didn't change, so you still type `aws sagemaker`.

**Which one should I use?**

| Need | Use |
|---|---|
| A common task, such as reading an invoice | An [AI service](aws-ai-services.md) |
| A chatbot or a summary | Amazon Bedrock |
| A prediction from **your own data**, such as "which customer will leave?" | SageMaker AI |

## 5. SageMaker features on the slide

| Feature | In simple words | Now |
|---|---|---|
| **Studio** | A website where you do all the ML work | Open. The old one is "Studio Classic" |
| **AutoML (Autopilot)** | Tries many models and picks the best | Open. The screens are now in **Canvas** |
| **Built-in algorithms** | Ready-made algorithms, such as XGBoost | Open |
| **Notebook instances** | A managed server with Jupyter | Open |
| **Training and tuning** | Runs training on one or many servers | Open |
| **Model deployment** | Puts the model behind an endpoint | Open |
| **Ground Truth** | People label your data | **Closed to new customers** |
| **Model Monitor** | Warns when the model gets worse | **Closed to new customers** |
| **Pipelines** | Automates all the steps | Open |
| **Shadow testing** | Tests a new model with real traffic | Open |
| **Geospatial ML** | ML for maps and satellite images | **Closed to new customers** |

## 6. Studio and notebook instances

A **Jupyter notebook** is a web page where you write code, run it and see the result below it.

| | **Studio** | **Notebook instance** |
|---|---|---|
| What | A full workplace: notebooks, code editor, jobs, models, pipelines | One server with Jupyter |
| Good for | Teams, new projects | One person, simple work |
| Stop when idle | Has an idle shutdown setting | You stop it, or use a script |

> **Studio Classic**, the older version, got its last updates in December 2024, and you can't create new apps in it. Old course videos may show those screens.

**Cost:** a notebook server costs money **while it is running**, even when nobody uses it. Stop it at the end of the day:

```bash
aws sagemaker stop-notebook-instance --notebook-instance-name demo-notebook
```

After you stop it, you still pay for its storage.

## 7. Autopilot and Canvas

**AutoML** means the machine does the data scientist's repeated work. You give a table and say which column to predict. **Autopilot** then:

1. Studies and prepares the data.
2. Tries different algorithms.
3. Tunes their settings.
4. Shows a list with the best model first.
5. Can deploy the best one for you.

**Where is it now?** Since November 30, 2023, the Autopilot screens are part of **SageMaker Canvas**, a tool that needs **no code**. Developers can still use the AutoML API.

**Production example:** a sales analyst uploads two years of sales to Canvas, chooses the column "sales next month", and gets a forecast without writing code.

> **Log out of Canvas** when you finish. You pay for as long as its server runs, and closing the browser tab may not stop it.

## 8. Training and tuning

A **training job** starts servers, copies the data from S3, trains, saves the model to S3 and **stops the servers**. You pay only for the job time.

| Feature | Meaning |
|---|---|
| **Distributed training** | Splits the work across many GPUs or servers |
| **Automatic model tuning** | Tries many hyperparameters and keeps the best |
| **Managed Spot Training** | Uses spare AWS servers, up to **90%** cheaper |

> AWS can take a Spot server back. Turn on **checkpoints** (saved progress in S3), so the job continues from the last save. If there is no Spot server, the job **waits** and then stops. It doesn't change to a normal server.

## 9. Deployment

An **endpoint** is an address that your app calls to get a prediction. There are four ways to deploy:

| Option | Use when | Request size | Time limit |
|---|---|---|---|
| **Real-time** | Steady traffic, fast answers | 25 MB | 60 seconds (8 minutes for streaming) |
| **Serverless** | Traffic comes and goes | 4 MB | 60 seconds |
| **Asynchronous** | Big files, slow work | 1 GB | 1 hour |
| **Batch transform** | A large set of data, no live app | Data sets of many GB | Days |

| Option | Cost when there are no requests |
|---|---|
| **Real-time** | You still pay for the running servers |
| **Serverless** | Nothing |
| **Asynchronous** | Can scale down to zero servers |
| **Batch transform** | No endpoint. The servers stop after the job |

A **multi-model endpoint** keeps many models on the same servers, which costs less. Example: one small model for each of 200 shops. A model that isn't used often is slower the first time, because it must load from S3.

> **The most common surprise on the bill** is a real-time endpoint left running after a demo. Delete it:

```bash
aws sagemaker list-endpoints
aws sagemaker delete-endpoint --endpoint-name demo-endpoint
```

## 10. Shadow testing

You have a new model. Is it safe for production?

```text
App ─> endpoint ─┬─> current model ─> answer goes to the app
                 └─> new model (shadow) ─> answer is only saved, to compare
```

The new model gets a **copy** of the real requests. Users never see its answers, so a bad model can't hurt them. You pay for both while the test runs.

It doesn't work with serverless, asynchronous or multi-model endpoints.

## 11. Pipelines

SageMaker Pipelines is like **Jenkins for ML**. It runs the steps in order, each time in the same way.

```text
Prepare data ─> Train ─> Test ─> accuracy above 90%? ─yes─> Register ─> Approve ─> Deploy
                                        └─no─> Stop
```

- Build it with drag and drop in Studio, or with Python.
- The **Model Registry** keeps every model version, and shows which one is approved.
- Pipelines itself has no extra charge. You pay for the jobs that it runs.

| DevOps | MLOps |
|---|---|
| Code changes start a build | New **data** or new code starts training |
| Unit tests | Accuracy tests |
| Docker image in a registry | Model in the Model Registry |
| Roll out to production | Shadow test, then deploy |
| Monitor errors and CPU | Also monitor **drift** |

## 12. Closed to new customers

AWS put these SageMaker AI features in **maintenance** (announced June 30, 2026). New customers can't start using them. Existing customers can continue, and AWS still fixes security problems, but there are **no new features**.

| Feature | What it does | What to use now |
|---|---|---|
| **Ground Truth** | Data labelling by people | AWS doesn't name a replacement. You can use a labelling company or an open-source tool such as Label Studio |
| **Model Monitor** | Finds drift in production | AWS's open-source monitoring examples, Quick Sight dashboards and CloudWatch |
| **Clarify** | Finds bias, and explains predictions | The open-source `shap` library. For language models, Bedrock Evaluations |
| **Geospatial** | ML for maps | AWS doesn't name a replacement. Existing users should export their jobs to S3 |
| **Also closed** | **A2I** (human review), **Debugger**, **Role Manager**, **Studio Lab** | See the AWS page for each |

> **Amazon Mechanical Turk**, the public group of workers for Ground Truth, **closed completely** on September 30, 2026. Existing Ground Truth customers can use their own staff or a vendor.

For a course or exam, you should still know what these features do. **The ideas haven't changed:** you still need labelled data, and you still need to watch for drift.

## 13. Production example

A mobile company wants to know which customers will leave next month (**churn**).

| Step | Tool | What the team does |
|---|---|---|
| 1 | S3 | Saves two years of customer data. The label is "left" or "stayed" |
| 2 | Studio | Cleans the data, and adds the feature "complaints in the last 30 days" |
| 3 | Training job with XGBoost | Trains on Spot servers to save money |
| 4 | Automatic model tuning | Finds the best settings |
| 5 | Test data | Checks the model with customers it has never seen |
| 6 | Pipelines and Model Registry | Repeats all of this every month. A manager approves the model |
| 7 | Batch transform | Scores all customers every night. No endpoint is needed |
| 8 | CloudWatch | Warns the team when the results change a lot |

The support team then calls the customers with the highest risk.

**Why not a real-time endpoint?** Nobody needs the answer in one second. A nightly batch job is cheaper.

## 14. Common problems

| Problem | What to check |
|---|---|
| High bill with no traffic | Look for running endpoints, notebook servers, Studio spaces and Canvas sessions, in **every Region** |
| Good in training, bad in production | Overfitting, or the real data is different from the training data |
| One type is always wrong | Are there enough examples with that label? |
| Training job can't read the data | Does the SageMaker **execution role** have access to the S3 bucket and KMS key? |
| `ResourceLimitExceeded` | The quota for that instance type may be 0. Ask for more in Service Quotas |
| The Spot job started again from zero | Turn on checkpoints |
| The first request to a multi-model endpoint is slow | The model is loading. Use its own endpoint if speed matters |
| Ground Truth or Model Monitor doesn't work in a new account | They are closed to new customers |

## 15. Quick revision

- Lifecycle: **label, train, test, improve, deploy, watch**.
- **Training** = learning. **Inference** = using.
- Test with data the model has **never seen**.
- A model knows only the labels it was trained with.
- **SageMaker AI** = the new name of the ML service.
- **Autopilot** = automatic models, now inside **Canvas**.
- **Endpoint types:** real-time, serverless, asynchronous. **Batch transform** has no endpoint.
- **Shadow test** = real traffic, but users don't see the answers.
- **Pipelines** = CI/CD for ML.
- **Ground Truth, Model Monitor, Clarify, Geospatial** = closed to new customers.
- **Delete endpoints and stop notebooks** after practice.

## References

- [What is SageMaker AI, and the name change](https://docs.aws.amazon.com/sagemaker/latest/dg/whatis.html)
- [AWS services in maintenance](https://docs.aws.amazon.com/general/latest/gr/maintenance_services.html)
- Availability: [Ground Truth](https://docs.aws.amazon.com/sagemaker/latest/dg/sms.html), [Model Monitor](https://docs.aws.amazon.com/sagemaker/latest/dg/model-monitor-availability-change.html), [Clarify](https://docs.aws.amazon.com/sagemaker/latest/dg/clarify-availability-change.html), [Geospatial](https://docs.aws.amazon.com/sagemaker/latest/dg/geospatial-availability-change.html) and [Mechanical Turk](https://docs.aws.amazon.com/sagemaker/latest/dg/sms-workforce-management-public.html)
- [Autopilot and Canvas](https://docs.aws.amazon.com/sagemaker/latest/dg/use-auto-ml.html)
- [Studio Classic](https://docs.aws.amazon.com/sagemaker/latest/dg/studio.html)
- [Managed Spot Training](https://docs.aws.amazon.com/sagemaker/latest/dg/model-managed-spot-training.html)
- [Inference options](https://docs.aws.amazon.com/sagemaker/latest/dg/deploy-model-options.html), [multi-model endpoints](https://docs.aws.amazon.com/sagemaker/latest/dg/multi-model-endpoints.html) and [shadow tests](https://docs.aws.amazon.com/sagemaker/latest/dg/shadow-tests.html)
- [Pipelines](https://docs.aws.amazon.com/sagemaker/latest/dg/pipelines.html)
- [Where to shut down resources](https://docs.aws.amazon.com/sagemaker/latest/dg/sm-shut-down-resources-per-feature.html)
