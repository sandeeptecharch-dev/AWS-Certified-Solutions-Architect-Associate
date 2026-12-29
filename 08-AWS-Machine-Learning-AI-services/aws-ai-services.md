# AWS AI Services

These are ready-made AI services. You send an image, a sound file or some text to an API, and AWS sends back the answer. You don't need to know machine learning (ML).

Related notes: [amazon-sagemaker.md](amazon-sagemaker.md) (build your own model), [s3-event-notifications-and-eventbridge.md](s3-event-notifications-and-eventbridge.md) (start a job when a file arrives)

Checked against the AWS documentation in December 2026. Some features on the slides are now closed to new customers. They are marked in each section.

## Contents

- [1. The idea in simple words](#1-the-idea-in-simple-words)
- [2. The three layers of AI and ML on AWS](#2-the-three-layers-of-ai-and-ml-on-aws)
- [3. Which service do I need?](#3-which-service-do-i-need)
- [4. Amazon Rekognition: images and video](#4-amazon-rekognition-images-and-video)
- [5. Amazon Polly: text to speech](#5-amazon-polly-text-to-speech)
- [6. Amazon Transcribe: speech to text](#6-amazon-transcribe-speech-to-text)
- [7. Amazon Textract: text from documents](#7-amazon-textract-text-from-documents)
- [8. Amazon Translate: one language to another](#8-amazon-translate-one-language-to-another)
- [9. Amazon Comprehend: meaning of text](#9-amazon-comprehend-meaning-of-text)
- [10. Amazon Kendra: company search](#10-amazon-kendra-company-search)
- [11. Amazon Connect: contact center](#11-amazon-connect-contact-center)
- [12. Production example](#12-production-example)
- [13. What changed since the slides](#13-what-changed-since-the-slides)
- [14. Common problems](#14-common-problems)
- [15. Quick revision](#15-quick-revision)
- [References](#references)

## 1. The idea in simple words

Think of a person who works in an office.

| The person uses | To | AWS service |
|---|---|---|
| Eyes | See what is in a photo or video | **Rekognition** |
| Mouth | Read text aloud | **Polly** |
| Ears | Listen and write down the words | **Transcribe** |
| Eyes and a pen | Copy the data from a paper form | **Textract** |
| A second language | Translate a letter | **Translate** |
| Understanding | Know if a customer is happy or angry | **Comprehend** |
| Memory of all the files | Find the right answer | **Kendra** |
| A phone and a desk | Talk to customers | **Connect** |

## 2. The three layers of AI and ML on AWS

| Layer | For | You do | AWS does | Examples |
|---|---|---|---|---|
| **AI services** (top) | People with no ML experience | Call an API | Everything else | Rekognition, Polly, Transcribe |
| **ML platform** (middle) | Developers and data scientists | Bring data and train a model | Servers, scaling and tools | SageMaker AI |
| **Infrastructure and frameworks** (bottom) | ML experts | Almost everything | The hardware and base images | EC2 with GPUs, PyTorch |

At the top it is easy, but you can change little. At the bottom you control everything, but you do more work. **Start at the top**, and go down only when the ready-made service isn't good enough.

**Words in the bottom layer**

| Word | Meaning |
|---|---|
| **CPU and GPU** | A CPU does general work. A GPU does many small calculations at the same time, so it is much faster for deep learning |
| **Inferentia** | An AWS chip for **using** a trained model (inference) at a lower cost |
| **EFA** | Elastic Fabric Adapter: a fast network between EC2 instances, for training on many servers |
| **Deep Learning AMI** | An EC2 image with the drivers and ML frameworks already installed |
| **Deep Learning Containers** | The same idea as Docker images |
| **PyTorch, TensorFlow, Keras** | Frameworks for building deep learning models |
| **scikit-learn** | A library for classic ML on tables of data |
| **MXNet and Gluon** | An older framework, and its simple interface |

> **Two notes on the slide**
>
> - **MXNet is retired.** The Apache project ended in September 2023. Gluon was part of it. Use PyTorch or TensorFlow for new work.
> - The slide shows Inferentia only. AWS also has **Trainium**, a newer chip for **training** large models, and for using them.

**Amazon Bedrock** isn't on the slides either. It gives you generative AI models, such as Claude, through an API. AWS now recommends it as the replacement for some features below.

## 3. Which service do I need?

| You have | You want | Service |
|---|---|---|
| Photo or stored video | Objects, faces, unsafe content | Rekognition |
| Photo or scan of a **document** | Text, forms and tables | Textract |
| Text | Audio | Polly |
| Audio | Text | Transcribe |
| Text in one language | Text in another language | Translate |
| Text | Feeling, names, main phrases | Comprehend |
| Many company documents | A search that understands questions | Kendra (existing customers), Bedrock Managed Knowledge Base (new) |
| Customers who call or chat | A contact center | Connect |

**Easy to mix up**

- **Polly and Transcribe** are opposites. Polly **speaks**. Transcribe **listens**.
- **Rekognition and Textract** both read text in images. Use Rekognition for a few words in a photo, such as a road sign. Use Textract for documents.
- **Textract and Comprehend** work together. Textract **gets** the text. Comprehend **understands** it.

## 4. Amazon Rekognition: images and video

It finds people, objects, text and scenes, and gives a **confidence** score for each. In the slide: person 99.3%, mountain bike 99.1%, rock 82.8%.

| Feature | Production example |
|---|---|
| Labels (objects and scenes) | Add search words to product photos |
| Face detection and analysis | Check that a profile photo shows one face, with open eyes |
| Face comparison | Compare a selfie with an ID card photo |
| Face search | Find a person in your own collection of faces |
| Content moderation | Block explicit photos before other users see them |
| Celebrity recognition | Tag famous people in a news archive |
| Text in image | Read a number plate or a T-shirt number |
| Video segment detection | Find black frames and end credits, to place adverts |

```bash
aws rekognition compare-faces \
  --source-image '{"S3Object":{"Bucket":"awswithsandeep","Name":"id-card.jpg"}}' \
  --target-image '{"S3Object":{"Bucket":"awswithsandeep","Name":"selfie.jpg"}}' \
  --similarity-threshold 99
```

- Images: JPEG or PNG, up to **15 MB** from S3. Stored video: up to **10 GB** and **6 hours**.
- An image gets an answer at once. A stored video is a **job**: you start it, and read the result later.
- A score is a guess, not a proof. AWS says to use **99% or higher** for important face matches such as building access, and to have a **person check** the result.
- Face data is sensitive. Get consent, and check the law in your country.

> **Closed to new customers since April 30, 2026:** **streaming video** ("Streaming Video Events" in the slide's menu) and **bulk image analysis** ("Bulk Analysis"). Accounts that used them in the last 12 months can continue. Others can call the normal image API for each frame or each image. Everything else in Rekognition is still open.

## 5. Amazon Polly: text to speech

You send text, and get audio, such as an MP3 file.

**Production examples:** a "listen to this article" button, a phone system that reads your account balance, voice messages in a car.

| Voice type | Use |
|---|---|
| **Standard** | The basic one |
| **Neural** | Sounds more natural |
| **Long-form** | Long articles and training content |
| **Generative** | The most human-like, for conversation |

Not every voice works with every type or in every Region.

**SSML** is text with tags that control the speech. This is how you add the pauses in the slide:

```xml
<speak>Your balance is zero. <break time="1s"/> Please call us.</speak>
```

A **lexicon** is your own list of pronunciations, for example to say "AWS" as "Amazon Web Services".

```bash
aws polly synthesize-speech --engine neural --voice-id Kajal \
  --language-code hi-IN --output-format mp3 \
  --text "नमस्ते, आपका ऑर्डर भेज दिया गया है" order.mp3
```

> **Save money:** store the audio in S3 and play it again. Don't create the same sentence for every user.

## 6. Amazon Transcribe: speech to text

This is **automatic speech recognition (ASR)**. It works on a file in S3 (**batch**) or on live audio (**streaming**).

| Feature | Meaning |
|---|---|
| **Language identification** | Finds the spoken language by itself |
| **Speaker labels** | "Speaker 0 said this, speaker 1 said that" |
| **Channel identification** | Separates the agent and the customer when each has their own audio channel |
| **Custom vocabulary** | Teaches it your product names and acronyms |
| **PII redaction** | Hides personal data such as names and card numbers |
| **Toxicity detection** | Finds hate speech, insults and threats |
| **Call Analytics** | Feeling, issues and categories for support calls |
| **Transcribe Medical** | For clinical speech. US English only |

**Production examples:** text of every support call, subtitles for training videos, a video archive that you can search by words.

```bash
aws transcribe start-transcription-job \
  --transcription-job-name support-call-1001 \
  --media MediaFileUri=s3://awswithsandeep/calls/1001.mp3 \
  --output-bucket-name awswithsandeep \
  --language-code en-IN \
  --content-redaction RedactionType=PII,RedactionOutput=redacted
```

> **Three notes on the slide**
>
> - **"Automatically removes PII"** is true only after you **turn it on** for the job. It is off unless you ask for it.
> - Redaction works for English, French, German, Italian, Portuguese and Spanish. It **doesn't work for Hindi**, and you can't use it together with language identification.
> - **"100+ languages"** counts dialects separately. The AWS list has more than 100 language codes, but English alone has nine of them. It is about 90 different languages. Not every feature works in every language. Toxicity detection, for example, is only for **US English** files.

Redaction can miss something, so check a sample before you share the text.

## 7. Amazon Textract: text from documents

Simple **OCR** (optical character recognition) gives you only the words. Textract also understands the **layout**: which value belongs to which field, and which cell belongs to which row.

```text
Driving licence photo ─> Textract ─> Name: JANE A SAMPLE, DOB: 01-01-83, ...
```

| You choose | You get |
|---|---|
| **Raw text** | All the words and lines |
| **Layout** | Titles, paragraphs, headers, lists |
| **Forms** | Pairs, such as `Name = Jane` |
| **Tables** | Rows and cells |
| **Queries** | The answer to your question, such as "What is the total?" |
| **Signatures** | Where a signature is |

There are also ready-made APIs for **invoices and receipts**, **identity documents** and **loan documents**.

```bash
aws textract analyze-document \
  --document '{"S3Object":{"Bucket":"awswithsandeep","Name":"invoice.png"}}' \
  --feature-types TABLES FORMS
```

- **Handwriting:** yes, as in the slide's demo, but **only in English**. Printed text works in more than 40 languages, depending on the feature.
- Files: JPEG, PNG, PDF and TIFF.
- An answer at once: **1 page**, up to 10 MB. For more pages, start a **job**: up to 3,000 pages and 500 MB.

**New since the slides:** everything above is now called **Textract Core**. **Textract Insights** is a newer option that uses generative AI. It splits a file with many documents, fills your own list of fields, and hides personal data. For now it is only in N. Virginia and Oregon.

**Production example:** an insurance company gets 5,000 claim forms a day. Textract reads them. A person checks only the forms with a **low confidence** score.

## 8. Amazon Translate: one language to another

It translates between **75 languages**, including Hindi, Tamil, Telugu and Marathi. If you don't know the source language, use `auto`.

| | **Real-time** | **Batch** |
|---|---|---|
| Input | Short text, or one document | A folder of files in S3 |
| Files | `.txt`, `.html`, `.docx` | Also `.xlsx`, `.pptx`, `.xlf` |
| Example | Chat messages | 10,000 product pages |

| Setting on the slide | What it does |
|---|---|
| **Custom terminology** | Keeps your words fixed, such as brand names |
| **Brevity** | Gives a shorter translation. Real-time text only |
| **Formality** | Formal or informal tone |
| **Profanity masking** | Hides bad words |

The last three don't work for every language.

```bash
aws translate translate-text \
  --source-language-code auto --target-language-code es \
  --text "Your order has been shipped"
```

> With `auto`, Translate uses Comprehend to find the language, and you pay for Comprehend too. Send the source language when you know it.

## 9. Amazon Comprehend: meaning of text

It uses **natural language processing (NLP)** to find the meaning in text.

Example: *"Sandeep bought a laptop in Pune. The delivery was very slow."*

| Insight | Result |
|---|---|
| **Language** | English |
| **Entities** | Sandeep (person), Pune (location) |
| **Key phrases** | a laptop, the delivery |
| **Sentiment** | Positive, negative, neutral or mixed. Probably negative here |
| **PII** | Finds personal data such as names. English and Spanish only |

You can also train a **custom classifier** with your own labels, such as "refund", "delivery" and "complaint".

```bash
aws comprehend detect-sentiment --language-code en \
  --text "The delivery was very slow"
```

- Most insights work in **12 languages**, including Hindi.
- **Comprehend Medical** finds conditions, medicines and patient details in clinical notes. English only. A medical professional must check the result.

> **Closed to new customers:** **topic modeling** ("organizes text files by topic" on the slide), **event detection** and **prompt safety classification**. Accounts that used them in the last 12 months can continue. AWS suggests a Bedrock model for topics and events, and **Bedrock Guardrails** for prompt safety.

## 10. Amazon Kendra: company search

Kendra is a search for company documents. You ask a normal question, and it finds the **answer**, not only pages with the same words.

```text
S3, SharePoint, Confluence, Slack ─> connectors ─> Kendra index <─ "When is the next holiday?"
```

1. **Connectors** bring in documents from many places.
2. Kendra builds an **index**.
3. Employees ask questions.
4. It learns from feedback, such as which results people choose.

> **Kendra is closed to new customers since July 30, 2026.** It is in **maintenance mode**: existing customers can use it and get security fixes, but it gets no new features. AWS recommends **Amazon Bedrock Managed Knowledge Base** for new search projects. For a course or exam, learn what Kendra is. For a new project, don't choose it.

The **180+ connectors** on the slide are about 30 from AWS and 150 from partners.

## 11. Amazon Connect: contact center

It is a complete **contact center in the cloud**: phone, chat, SMS, email and tasks. You don't buy phone hardware.

- **Flows:** drag and drop the steps, such as "Press 1 for orders".
- **Agent workspace:** when an agent accepts a call, they see the customer details, the case and suggested answers on one screen.
- **Integration:** works with CRM systems, and with AWS services such as Lambda.
- **Analytics:** reports, and the feeling of a conversation.

**Production example:** a customer calls. A Lambda function finds the order by the phone number. The flow says "Your order arrives today", and most customers never need an agent.

> **New name:** this product is now called **Amazon Connect Customer** (April 2026). "Amazon Connect" is now a family of products, which also has Decisions (supply chain), Talent (hiring) and Health (health care). Courses still use the older name.

## 12. Production example

An online shop wants to understand its support calls.

```text
Call recording ─> S3 ─> Lambda ─> Transcribe ─> text ─┬─> Translate  (to English)
                                                      └─> Comprehend (sentiment)
                                                               │
                                     alert to the manager <─ very negative
```

| Step | Service | What happens |
|---|---|---|
| 1 | Connect | Records the call and saves it in S3 |
| 2 | S3 event and Lambda | A new file starts the work |
| 3 | Transcribe | Makes the text, with speaker labels. PII redaction is on |
| 4 | Comprehend | Finds the sentiment and key phrases |
| 5 | Translate | Makes an English copy for the head office |
| 6 | SNS | Warns the manager about very unhappy customers |
| 7 | Polly | Reads the "sorry" message in the next automatic call |

The team doesn't train a model or manage a server. For support calls only, **Transcribe Call Analytics** can replace steps 3 and 4.

> For Hindi calls, redaction isn't available in Transcribe. Keep the bucket private and encrypted, and limit who can read the text.

## 13. What changed since the slides

| On the slide | Now |
|---|---|
| Kendra | Closed to new customers since July 30, 2026. Use Bedrock Managed Knowledge Base |
| Comprehend: group files by topic | Closed to new customers. Use a Bedrock model |
| Rekognition: Bulk Analysis and Streaming Video Events | Closed to new customers since April 30, 2026. Use the image API |
| Amazon Connect | The contact center is now **Amazon Connect Customer** |
| Transcribe removes PII automatically | Only when you turn it on, and not for every language |
| Textract reads handwriting | Yes, in English only |
| MXNet and Gluon | Retired in 2023 |

**Closed to new customers** doesn't mean deleted. Existing customers can continue, but there are no new features.

## 14. Common problems

| Problem | What to check |
|---|---|
| `AccessDenied` or "can't get object from S3" | Can the user or role read the bucket and the KMS key? Is the bucket in the **same Region**? |
| A feature isn't in the console | Is it available in this Region? Is it closed to new customers? |
| Personal data is still in the transcript | Was PII redaction turned on? Does it support the language? |
| Textract reads handwriting badly | Is it English? Is the photo clear and straight? |
| Textract refuses a PDF | More than 1 page needs a **job** (asynchronous API) |
| Product names are wrong | Transcribe: custom vocabulary. Translate: custom terminology. Polly: lexicon |
| Wrong face match | Raise the similarity threshold, and add a human check |
| `ThrottlingException` | Too many requests. Retry with a delay, or ask for a higher quota |
| High bill | Don't process the same file twice. Save the results |

## 15. Quick revision

- Three layers: **AI services** (call an API), **SageMaker AI** (build a model), **infrastructure** (control everything).
- **Rekognition** = images and video. **Textract** = documents.
- **Polly** = text to speech. **Transcribe** = speech to text.
- **Translate** = language. **Comprehend** = meaning and feeling.
- **Kendra** = company search, closed to new customers.
- **Connect** = contact center, now Amazon Connect Customer.
- PII redaction in Transcribe must be **turned on**.
- Textract handwriting = **English only**.
- Every answer has a **confidence** score. Ask a person to check important decisions.

## References

- [AWS services in maintenance](https://docs.aws.amazon.com/general/latest/gr/maintenance_services.html)
- Rekognition: [availability change](https://docs.aws.amazon.com/rekognition/latest/dg/rekognition-availability-changes.html), [limits](https://docs.aws.amazon.com/rekognition/latest/dg/limits.html) and [face matching advice](https://docs.aws.amazon.com/rekognition/latest/dg/considerations-public-safety-use-cases.html)
- [Polly features](https://aws.amazon.com/polly/features/)
- Transcribe: [languages](https://docs.aws.amazon.com/transcribe/latest/dg/supported-languages.html), [PII redaction](https://docs.aws.amazon.com/transcribe/latest/dg/pii-redaction-batch.html) and [toxicity](https://docs.aws.amazon.com/transcribe/latest/dg/toxicity.html)
- Textract: [Core and Insights](https://docs.aws.amazon.com/textract/latest/dg/what-is.html) and [limits](https://docs.aws.amazon.com/textract/latest/dg/limits-document.html)
- Translate: [how it works](https://docs.aws.amazon.com/translate/latest/dg/how-it-works.html) and [languages](https://docs.aws.amazon.com/translate/latest/dg/what-is-languages.html)
- Comprehend: [availability change](https://docs.aws.amazon.com/comprehend/latest/dg/comprehend-availability-change.html), [languages](https://docs.aws.amazon.com/comprehend/latest/dg/supported-languages.html) and [Comprehend Medical](https://docs.aws.amazon.com/comprehend/latest/dg/comprehend-medical.html)
- Kendra: [availability change](https://docs.aws.amazon.com/kendra/latest/dg/kendra-availability-change.html) and [connectors](https://aws.amazon.com/kendra/connectors)
- Connect: [what it is, and the new name](https://docs.aws.amazon.com/connect/latest/adminguide/what-is-amazon-connect.html)
- [MXNet retirement](https://attic.apache.org/projects/mxnet.html) and [Trainium](https://aws.amazon.com/ai/machine-learning/trainium/)
